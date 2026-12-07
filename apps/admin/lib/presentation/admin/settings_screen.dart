import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
import 'license_modules_panel.dart';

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
  String _kitchenPrintMode = 'when_no_kds';
  final _hallDisplayMinutes = TextEditingController(text: '10');
  final _hallDisplayMessage = TextEditingController();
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
    _hallDisplayMinutes.dispose();
    _hallDisplayMessage.dispose();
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
        _kitchenPrintMode = settings.kitchenPrintMode;
        _hallDisplayMinutes.text = '${settings.hallDisplayShowMinutes}';
        _hallDisplayMessage.text = settings.hallDisplayMessage;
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
        'kitchen_print_mode': _kitchenPrintMode,
        'hall_display_show_minutes':
            int.tryParse(_hallDisplayMinutes.text.trim())?.clamp(1, 120) ?? 10,
        'hall_display_message': _hallDisplayMessage.text.trim(),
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

  void _markDirty() => setState(() => _dirty = true);

  List<String> get _changedLabels {
    final s = _loaded;
    if (s == null) return const ['Settings'];
    final labels = <String>[];
    if (_name.text.trim() != s.restaurantName) labels.add('Restaurant name');
    if (_phone.text.trim() != s.contactPhone) labels.add('Contact phone');
    if (_address.text.trim() != s.address) labels.add('Address');
    if (_currency != s.currency) labels.add('Currency');
    final taxPercent = s.taxBps / 100;
    final taxText = taxPercent == taxPercent.roundToDouble()
        ? taxPercent.toStringAsFixed(0)
        : taxPercent.toStringAsFixed(2);
    if (_tax.text.trim() != taxText) labels.add('Tax rate');
    if (_serviceMode != s.serviceChargeMode) labels.add('Service charge mode');
    final servicePercent = s.serviceChargeBps / 100;
    final serviceText = servicePercent == servicePercent.roundToDouble()
        ? servicePercent.toStringAsFixed(0)
        : servicePercent.toStringAsFixed(2);
    if (_serviceMode == ServiceChargeMode.fixed && _servicePercent.text.trim() != serviceText) {
      labels.add('Service charge');
    }
    final configured = s.customerPrinter.trim().isNotEmpty ? s.customerPrinter.trim() : _autoSelectedPrinter;
    if ((_selectedPrinter ?? '') != (configured ?? '')) labels.add('Printer');
    return labels.isEmpty ? const ['Settings'] : labels;
  }

  InputDecoration _fieldDecoration({String? hint}) {
    return InputDecoration(
      hintText: hint,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.borderStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
    );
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

    final license = show('license') || show('module') || show('device') || q.isEmpty
        ? _SettingsCard(title: 'License and modules', child: const LicenseModulesPanel())
        : null;
    final branding = show('branding') || show('restaurant') || show('contact') || show('address') || q.isEmpty
        ? _brandingCard()
        : null;
    final payments = show('currency') || show('tax') || show('service') || show('payment') || q.isEmpty
        ? _paymentsCard()
        : null;
    final printer = show('printer') || show('receipt') || show('qr') || q.isEmpty ? _printerCard() : null;
    final network = show('network') || show('pairing') || q.isEmpty ? _networkCard(pairing) : null;
    final backup = show('backup') || q.isEmpty ? _backupCard(settings?.lastSnapshotAt) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Settings',
          subtitle: 'Restaurant details, billing rules, printing and pairing for this terminal.',
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, _dirty ? 8 : 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 880;
                final pairs = <Widget>[
                  if (branding != null) branding,
                  if (payments != null) payments,
                  if (printer != null) printer,
                  if (network != null) network,
                ];
                return ListView(
                  children: [
                    if (license != null) ...[
                      license,
                      const SizedBox(height: 16),
                    ],
                    if (wide)
                      for (var i = 0; i < pairs.length; i += 2) ...[
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: pairs[i]),
                              if (i + 1 < pairs.length) ...[
                                const SizedBox(width: 16),
                                Expanded(child: pairs[i + 1]),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ]
                    else
                      for (final card in pairs) ...[
                        card,
                        const SizedBox(height: 16),
                      ],
                    if (backup != null) backup,
                    if (_dirty) const SizedBox(height: 8),
                  ],
                );
              },
            ),
          ),
        ),
        if (_dirty) _unsavedBar(),
      ],
    );
  }

  Widget _unsavedBar() {
    final labels = _changedLabels;
    final summary = labels.length == 1
        ? '1 unsaved change · ${labels.first}'
        : '${labels.length} unsaved changes · ${labels.take(3).join(', ')}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              summary,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.surface),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _load,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                foregroundColor: AppColors.surface,
                side: BorderSide(color: AppColors.surface.withValues(alpha: 0.25)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text(
                'Discard',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text(
                'Save changes',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brandingCard() {
    return _SettingsCard(
      title: 'Restaurant branding',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              AppLogo(size: 64),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Prints on 80 mm customer receipts at 60% width.',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _label('Restaurant name'),
          TextField(
            controller: _name,
            onChanged: (_) => _markDirty(),
            maxLength: ValidationLimits.restaurantName,
            decoration: _fieldDecoration(),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
          ),
          const SizedBox(height: 12),
          _label('Contact phone'),
          TextField(
            controller: _phone,
            onChanged: (_) => _markDirty(),
            keyboardType: TextInputType.phone,
            maxLength: ValidationLimits.contactPhone,
            decoration: _fieldDecoration(hint: '0329 6363486'),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
          ),
          const SizedBox(height: 12),
          _label('Address on receipt'),
          TextField(
            controller: _address,
            onChanged: (_) => _markDirty(),
            maxLines: 2,
            maxLength: ValidationLimits.restaurantAddress,
            decoration: _fieldDecoration(),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _paymentsCard() {
    return _SettingsCard(
      title: 'Currency, tax and service',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _label('Currency'),
                    DropdownButtonFormField<String>(
                      value: _currency,
                      decoration: _fieldDecoration(),
                      items: [
                        for (final code in _currencies)
                          DropdownMenuItem(
                            value: code,
                            child: Text('$code (${Money.symbols[code] ?? code})'),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _currency = v;
                          _dirty = true;
                        });
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _label('Tax rate'),
                    TextField(
                      controller: _tax,
                      onChanged: (_) => _markDirty(),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _fieldDecoration().copyWith(suffixText: '%'),
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Tax is applied to the items subtotal. 0% hides the tax line on receipts.',
            style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
          ),
          const SizedBox(height: 14),
          _label('Service charge mode'),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _ModeTile(
                  title: 'Manual',
                  hint: 'Counter types the amount on each bill',
                  selected: _serviceMode == ServiceChargeMode.manual,
                  onTap: () => setState(() {
                    _serviceMode = ServiceChargeMode.manual;
                    _dirty = true;
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ModeTile(
                  title: 'Fixed %',
                  hint: 'Prefills the charge, still editable',
                  selected: _serviceMode == ServiceChargeMode.fixed,
                  onTap: () => setState(() {
                    _serviceMode = ServiceChargeMode.fixed;
                    _dirty = true;
                  }),
                ),
              ),
            ],
          ),
          if (_serviceMode == ServiceChargeMode.fixed) ...[
            const SizedBox(height: 12),
            _label('Fixed service charge'),
            TextField(
              controller: _servicePercent,
              onChanged: (_) => _markDirty(),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _fieldDecoration().copyWith(suffixText: '%'),
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
            ),
          ],
        ],
      ),
    );
  }

  Widget _printerCard() {
    final printerValue = _printerNames.contains(_selectedPrinter) ? _selectedPrinter : null;
    final ready = printerValue != null && printerValue.isNotEmpty;
    ref.watch(modulesProvider);
    final kitchenOn = ref.read(modulesProvider.notifier).isActive('kitchen');
    return _SettingsCard(
      title: 'Printer and payment QR',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label('Receipt printer'),
          DropdownButtonFormField<String>(
            value: printerValue,
            isExpanded: true,
            decoration: _fieldDecoration(),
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
              style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
            ),
          ],
          if (kitchenOn) ...[
            const SizedBox(height: 14),
            _label('Kitchen paper tickets'),
            DropdownButtonFormField<String>(
              value: _kitchenPrintMode,
              decoration: _fieldDecoration(),
              items: const [
                DropdownMenuItem(value: 'always', child: Text('Always print')),
                DropdownMenuItem(value: 'when_no_kds', child: Text('Only when no kitchen display')),
                DropdownMenuItem(value: 'never', child: Text('Never (KDS only)')),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _kitchenPrintMode = v;
                  _dirty = true;
                });
              },
            ),
          ],
          const SizedBox(height: 14),
          _label('Hall display ready minutes'),
          TextField(
            controller: _hallDisplayMinutes,
            keyboardType: TextInputType.number,
            decoration: _fieldDecoration(hint: '10'),
            onChanged: (_) => setState(() => _dirty = true),
          ),
          const SizedBox(height: 14),
          _label('Hall display footer message'),
          TextField(
            controller: _hallDisplayMessage,
            decoration: _fieldDecoration(hint: 'Please collect your order when ready'),
            onChanged: (_) => setState(() => _dirty = true),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.circle, size: 8, color: ready ? AppColors.success : AppColors.textSubtle),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ready ? 'Ready' : 'No printer selected',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: ready ? AppColors.successText : AppColors.textSubtle,
                  ),
                ),
              ),
              OutlinedButton(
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
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.text,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text(
                  'Test print',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderStrong),
                  color: AppColors.surface,
                ),
                clipBehavior: Clip.antiAlias,
                child: _bankQrBytes == null
                    ? const Center(
                        child: Text(
                          'No QR',
                          style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: AppColors.textSubtle),
                        ),
                      )
                    : Image.memory(_bankQrBytes!, fit: BoxFit.contain),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bank / wallet QR',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Printed under the total so customers can pay by app.',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: _qrBusy ? null : _pickBankQr,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.text,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(
                  _bankQrBytes == null ? 'Upload QR' : 'Replace QR',
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (_bankQrBytes != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Remove QR',
                  onPressed: _qrBusy ? null : _clearBankQr,
                  icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _networkCard(String pairing) {
    final hostId = _loaded?.hostId;
    final shortId = (hostId != null && hostId.length >= 8)
        ? 'ts-${hostId.substring(hostId.length - 6)}'
        : (hostId ?? '—');
    final lan = _loaded == null ? '—' : '${_loaded!.lanIp}:${_loaded!.port}';

    return _SettingsCard(
      title: 'Network and pairing',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pairing.isNotEmpty)
                Container(
                  width: 132,
                  height: 132,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: QrImageView(data: pairing, size: 116),
                )
              else
                Container(
                  width: 132,
                  height: 132,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Text(
                    'Offline',
                    style: TextStyle(fontFamily: 'Inter', color: AppColors.textSubtle),
                  ),
                ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  children: [
                    _kv('Version', kAppVersion),
                    _kv('Host ID', shortId),
                    _kv('LAN address', lan),
                    _kv('Paired devices', 'See waiter tablets', last: true),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Scan from a waiter tablet to pair. If the IP changes, tablets find the host again by its ID.',
            style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
          ),
        ],
      ),
    );
  }

  Widget _backupCard(String? last) {
    final label = last == null
        ? 'No snapshot yet'
        : 'Last backup ${DateFormat('MMM d · h:mm a').format(DateTime.parse(last).toLocal())}';
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Backup',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(apiClientProvider).backupNow();
                await _load();
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Backup failed: $e')));
              }
            },
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: AppColors.ink,
              foregroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text(
              'Back up now',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.textMuted,
        ),
      ),
    );
  }

  Widget _kv(String k, String v, {bool last = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSubtle),
            ),
          ),
          Text(
            v,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.title,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primaryTint : AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderStrong,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                hint,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}