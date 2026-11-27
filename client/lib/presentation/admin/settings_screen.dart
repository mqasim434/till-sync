import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/models/models.dart';
import '../../domain/validation_limits.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/app_logo.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _currencies = ['PKR', 'USD', 'EUR', 'GBP', 'AED', 'SAR', 'INR'];

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _tax = TextEditingController(text: '0');
  final _servicePercent = TextEditingController(text: '0');
  String _currency = 'PKR';
  ServiceChargeMode _serviceMode = ServiceChargeMode.manual;
  HostSettings? _loaded;
  Uint8List? _bankQrBytes;
  bool _dirty = false;
  bool _loading = true;
  bool _qrBusy = false;
  List<String> _printerNames = const [];
  String? _selectedPrinter;
  String? _autoSelectedPrinter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _tax.dispose();
    _servicePercent.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final api = ref.read(apiClientProvider);
      final settings = await api.fetchSettings();
      Map<String, dynamic>? printersDiag;
      try {
        printersDiag = await api.fetchPrinters();
      } catch (_) {}
      Uint8List? qr;
      if (settings.hasBankQr) {
        qr = await api.fetchBankQrImage();
      }
      if (!mounted) return;
      final names = ((printersDiag?['printers'] as List<dynamic>?) ?? [])
          .map((e) => (e as Map)['name'] as String? ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
      final selected = printersDiag?['selected'] as String?;
      final configured = settings.customerPrinter.trim().isNotEmpty
          ? settings.customerPrinter.trim()
          : selected;
      setState(() {
        _loaded = settings;
        _name.text = settings.restaurantName;
        _phone.text = settings.contactPhone;
        _address.text = settings.address;
        _currency = _currencies.contains(settings.currency) ? settings.currency : 'PKR';
        _serviceMode = settings.serviceChargeMode;
        final taxPercent = settings.taxBps / 100;
        _tax.text = taxPercent == taxPercent.roundToDouble()
            ? taxPercent.toStringAsFixed(0)
            : taxPercent.toStringAsFixed(2);
        final servicePercent = settings.serviceChargeBps / 100;
        _servicePercent.text = servicePercent == servicePercent.roundToDouble()
            ? servicePercent.toStringAsFixed(0)
            : servicePercent.toStringAsFixed(2);
        _bankQrBytes = qr;
        _printerNames = names;
        _autoSelectedPrinter = selected;
        _selectedPrinter = configured;
        _dirty = false;
        _loading = false;
      });
      ref.read(taxBpsProvider.notifier).state = settings.taxBps;
      ref.read(currencyProvider.notifier).state = _currency;
      ref.read(serviceChargeModeProvider.notifier).state = settings.serviceChargeMode;
      ref.read(serviceChargeBpsProvider.notifier).state = settings.serviceChargeBps;
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Restaurant name is required')),
      );
      return;
    }
    final taxPercent = double.tryParse(_tax.text.trim()) ?? 0;
    final taxBps = (taxPercent * 100).round().clamp(0, 5000);
    final servicePercent = double.tryParse(_servicePercent.text.trim()) ?? 0;
    final serviceBps = (servicePercent * 100).round().clamp(0, 10000);
    try {
      final saved = await ref.read(apiClientProvider).saveSettings({
        'restaurant_name': name,
        'contact_phone': _phone.text.trim(),
        'address': _address.text.trim(),
        'currency': _currency,
        'tax_bps': taxBps,
        'service_charge_mode': _serviceMode.name,
        'service_charge_bps': serviceBps,
        'customer_printer': _selectedPrinter ?? '',
        'kitchen_printer': _selectedPrinter ?? '',
      });
      ref.read(taxBpsProvider.notifier).state = taxBps;
      ref.read(currencyProvider.notifier).state = _currency;
      ref.read(serviceChargeModeProvider.notifier).state = _serviceMode;
      ref.read(serviceChargeBpsProvider.notifier).state = serviceBps;
      setState(() {
        _loaded = saved.copyWith(
          lanIp: _loaded?.lanIp ?? saved.lanIp,
          port: _loaded?.port ?? saved.port,
          lastSnapshotAt: _loaded?.lastSnapshotAt ?? saved.lastSnapshotAt,
          hasBankQr: _bankQrBytes != null,
        );
        _dirty = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Settings saved')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  Future<Uint8List> _toPngBytes(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final bd = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw StateError('Could not encode QR as PNG');
      return bd.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<void> _pickBankQr() async {
    if (_qrBusy) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
      allowMultiple: false,
    );
    final file = result?.files.single;
    final bytes = file?.bytes;
    if (bytes == null || bytes.isEmpty) return;
    setState(() => _qrBusy = true);
    try {
      // Thermal printers only rasterize PNG — convert JPG/WEBP before upload.
      final png = await _toPngBytes(bytes);
      final saved = await ref.read(apiClientProvider).uploadBankQr(
            bytes: png,
            mime: 'image/png',
          );
      if (!mounted) return;
      setState(() {
        _loaded = saved.copyWith(
          lanIp: _loaded?.lanIp ?? saved.lanIp,
          port: _loaded?.port ?? saved.port,
          lastSnapshotAt: _loaded?.lastSnapshotAt,
        );
        _bankQrBytes = png;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bank QR saved — it will print on customer receipts')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('QR upload failed: $e')));
    } finally {
      if (mounted) setState(() => _qrBusy = false);
    }
  }

  Future<void> _clearBankQr() async {
    if (_qrBusy) return;
    setState(() => _qrBusy = true);
    try {
      final saved = await ref.read(apiClientProvider).deleteBankQr();
      if (!mounted) return;
      setState(() {
        _loaded = saved.copyWith(
          lanIp: _loaded?.lanIp ?? saved.lanIp,
          port: _loaded?.port ?? saved.port,
          lastSnapshotAt: _loaded?.lastSnapshotAt,
        );
        _bankQrBytes = null;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not remove QR: $e')));
    } finally {
      if (mounted) setState(() => _qrBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final settings = _loaded;
    final pairing = settings?.pairing?.isNotEmpty == true
        ? settings!.pairing!
        : settings == null
            ? ''
            : 'tillsync://pair?host_id=${Uri.encodeComponent(settings.hostId ?? '')}'
                '&ip=${Uri.encodeComponent(settings.lanIp)}&port=${settings.port}';
    final q = widget.query.toLowerCase();
    bool show(String label) => q.isEmpty || label.toLowerCase().contains(q);

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('System Configuration', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.72)),
              const SizedBox(height: 8),
              const Text("Manage your restaurant terminal's core settings.", style: TextStyle(color: TillColors.muted, fontSize: 16)),
              const SizedBox(height: 24),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final two = constraints.maxWidth >= 900;
                    final cards = [
                      if (show('branding') || show('restaurant') || show('contact') || show('address') || q.isEmpty) _brandingCard(),
                      if (show('currency') || show('tax') || show('service') || show('payment') || q.isEmpty) _paymentsCard(),
                      if (show('printer') || show('receipt') || show('qr') || q.isEmpty) _printerCard(),
                      if (show('network') || show('pairing') || q.isEmpty) _networkCard(pairing),
                      if (show('backup') || q.isEmpty) _backupCard(settings?.lastSnapshotAt),
                    ];
                    if (two) {
                      return GridView.count(
                        crossAxisCount: 2,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                        childAspectRatio: 1.15,
                        children: cards,
                      );
                    }
                    return ListView.separated(
                      itemCount: cards.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 16),
                      itemBuilder: (_, i) => cards[i],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        if (_dirty)
          Positioned(
            right: 24,
            bottom: 24,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Text('Unsaved changes'),
                    const SizedBox(width: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Discard')),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: _save, child: const Text('Save Configuration')),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _brandingCard() {
    return _card(
      icon: Icons.storefront_outlined,
      title: 'Restaurant Branding',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              AppLogo(size: 72),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Logo prints on 80mm customer receipts (from assets/logo-transparent.png, 60% size).',
                  style: TextStyle(color: TillColors.muted, fontSize: 12, height: 1.35),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            onChanged: (_) => setState(() => _dirty = true),
            maxLength: ValidationLimits.restaurantName,
            decoration: const InputDecoration(labelText: 'Restaurant Name', counterText: ''),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            onChanged: (_) => setState(() => _dirty = true),
            keyboardType: TextInputType.phone,
            maxLength: ValidationLimits.contactPhone,
            decoration: const InputDecoration(
              labelText: 'Contact phone',
              hintText: '03296363486',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            onChanged: (_) => setState(() => _dirty = true),
            maxLines: 2,
            maxLength: ValidationLimits.restaurantAddress,
            decoration: const InputDecoration(
              labelText: 'Address (on receipt)',
              hintText: 'Near askari bank Burj Usman plaza Daulat Nagar',
              counterText: '',
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentsCard() {
    return _card(
      icon: Icons.payments_outlined,
      title: 'Currency, Tax & Service',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            value: _currency,
            decoration: const InputDecoration(labelText: 'Currency'),
            items: [
              for (final code in _currencies)
                DropdownMenuItem(value: code, child: Text('$code (${Money.symbols[code] ?? code})')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _currency = v;
                _dirty = true;
              });
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tax,
            onChanged: (_) => setState(() => _dirty = true),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Tax amount',
              suffixText: '%',
              helperText: 'Default is 0%. Applied to the order subtotal.',
            ),
          ),
          const SizedBox(height: 16),
          const Text('Service charges', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 8),
          SegmentedButton<ServiceChargeMode>(
            segments: const [
              ButtonSegment(value: ServiceChargeMode.manual, label: Text('Manual'), icon: Icon(Icons.edit_outlined, size: 16)),
              ButtonSegment(value: ServiceChargeMode.fixed, label: Text('Fixed %'), icon: Icon(Icons.percent, size: 16)),
            ],
            selected: {_serviceMode},
            onSelectionChanged: (set) {
              setState(() {
                _serviceMode = set.first;
                _dirty = true;
              });
            },
          ),
          const SizedBox(height: 8),
          Text(
            _serviceMode == ServiceChargeMode.manual
                ? 'Staff enter a service charge amount on each order (desktop and tablet).'
                : 'Service charge is calculated automatically as a percent of the bill subtotal.',
            style: const TextStyle(color: TillColors.muted, fontSize: 12, height: 1.35),
          ),
          if (_serviceMode == ServiceChargeMode.fixed) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _servicePercent,
              onChanged: (_) => setState(() => _dirty = true),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Service charge',
                suffixText: '%',
                helperText: 'Percent of order subtotal. Applied on admin and waiter carts.',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _printerCard() {
    final printerValue = _printerNames.contains(_selectedPrinter) ? _selectedPrinter : null;
    return _card(
      icon: Icons.print_outlined,
      title: 'Printer & Receipt QR',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pick the POS thermal printer below (not Print to PDF). Kitchen tickets print on place/edit; the customer bill prints from Order booth.',
            style: TextStyle(color: TillColors.muted, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: printerValue,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Receipt printer',
              helperText: 'Save settings after changing',
            ),
            items: [
              for (final name in _printerNames)
                DropdownMenuItem(value: name, child: Text(name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              _selectedPrinter = v;
              _dirty = true;
            }),
          ),
          if (_autoSelectedPrinter != null) ...[
            const SizedBox(height: 6),
            Text(
              'Auto-detected: $_autoSelectedPrinter',
              style: const TextStyle(color: TillColors.muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 16),
          const Text('Bank payment QR', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text(
            'Upload your bank / JazzCash / Easypaisa QR. If set, it prints large at the bottom of the customer bill for easy scanning. Leave empty to hide it.',
            style: TextStyle(color: TillColors.muted, fontSize: 12, height: 1.35),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0x80C6C6CD)),
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: _bankQrBytes == null
                    ? const Center(
                        child: Icon(Icons.qr_code_2, size: 40, color: TillColors.muted),
                      )
                    : Image.memory(_bankQrBytes!, fit: BoxFit.contain),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _qrBusy ? null : _pickBankQr,
                      icon: _qrBusy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.upload_file, size: 18),
                      label: Text(_bankQrBytes == null ? 'Upload bank QR' : 'Replace bank QR'),
                    ),
                    if (_bankQrBytes != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _qrBusy ? null : _clearBankQr,
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Remove QR'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                try {
                  if (_dirty) await _save();
                  final result = await ref.read(apiClientProvider).testPrint();
                  if (!mounted) return;
                  final printer = result['printer'] ?? _selectedPrinter ?? 'printer';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Test print sent to $printer')),
                  );
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Test print: $e')));
                }
              },
              icon: const Icon(Icons.print, size: 16),
              label: const Text('Test print'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _networkCard(String pairing) {
    final hostId = _loaded?.hostId;
    final shortId = (hostId != null && hostId.length >= 4)
        ? hostId.substring(hostId.length - 4)
        : hostId;
    return _card(
      icon: Icons.wifi_tethering,
      title: 'Network & Pairing',
      child: Column(
        children: [
          _kv('Host LAN IP', _loaded?.lanIp ?? '—'),
          _kv('Port', '${_loaded?.port ?? 3000}'),
          if (shortId != null && shortId.isNotEmpty) _kv('Host ID', '…$shortId'),
          const SizedBox(height: 12),
          if (pairing.isNotEmpty) QrImageView(data: pairing, size: 120),
          Text(
            pairing.isEmpty
                ? 'Host offline'
                : 'First-time tablet setup: scan this QR. After that, tablets rediscover the host automatically when the IP changes.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: TillColors.muted, fontSize: 12, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _backupCard(String? last) {
    final label = last == null ? 'No snapshot yet' : DateFormat('MMM d, hh:mm a').format(DateTime.parse(last).toLocal());
    return _card(
      icon: Icons.cloud_outlined,
      title: 'Data Backup',
      child: Column(
        children: [
          const Icon(Icons.cloud_upload_outlined, size: 40, color: TillColors.primary),
          const SizedBox(height: 8),
          const Text('Last Snapshot'),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: TillColors.ink),
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).backupNow();
                  await _load();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Backup failed: $e')));
                }
              },
              child: const Text('Backup Now'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(k, style: const TextStyle(color: TillColors.muted)),
          const Spacer(),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _card({required IconData icon, required String title, required Widget child}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: TillColors.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
