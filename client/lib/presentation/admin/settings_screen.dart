import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.query = ''});

  final String query;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _currencies = ['PKR', 'USD', 'EUR', 'GBP', 'AED', 'SAR', 'INR'];

  final _name = TextEditingController();
  final _customer = TextEditingController();
  final _kitchen = TextEditingController();
  final _tax = TextEditingController(text: '0');
  final _servicePercent = TextEditingController(text: '0');
  String _currency = 'PKR';
  ServiceChargeMode _serviceMode = ServiceChargeMode.manual;
  HostSettings? _loaded;
  bool _dirty = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _customer.dispose();
    _kitchen.dispose();
    _tax.dispose();
    _servicePercent.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await ref.read(apiClientProvider).fetchSettings();
      if (!mounted) return;
      setState(() {
        _loaded = settings;
        _name.text = settings.restaurantName;
        _customer.text = settings.customerPrinter;
        _kitchen.text = settings.kitchenPrinter;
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
    final taxPercent = double.tryParse(_tax.text.trim()) ?? 0;
    final taxBps = (taxPercent * 100).round().clamp(0, 5000);
    final servicePercent = double.tryParse(_servicePercent.text.trim()) ?? 0;
    final serviceBps = (servicePercent * 100).round().clamp(0, 10000);
    try {
      await ref.read(apiClientProvider).saveSettings({
        'restaurant_name': _name.text.trim(),
        'customer_printer': _customer.text.trim(),
        'kitchen_printer': _kitchen.text.trim(),
        'tax_bps': taxBps,
        'currency': _currency,
        'service_charge_mode': _serviceMode.name,
        'service_charge_bps': serviceBps,
      });
      ref.read(taxBpsProvider.notifier).state = taxBps;
      ref.read(currencyProvider.notifier).state = _currency;
      ref.read(serviceChargeModeProvider.notifier).state = _serviceMode;
      ref.read(serviceChargeBpsProvider.notifier).state = serviceBps;
      setState(() => _dirty = false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final settings = _loaded;
    final pairing = settings == null ? '' : '${settings.lanIp}:${settings.port}';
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
                      if (show('branding') || show('restaurant')) _brandingCard(),
                      if (show('currency') || show('tax') || show('service') || show('payment') || q.isEmpty) _paymentsCard(),
                      if (show('printer')) _printerCard(),
                      if (show('network') || show('pairing') || q.isEmpty) _networkCard(pairing),
                      if (show('backup') || q.isEmpty) _backupCard(settings?.lastSnapshotAt),
                    ];
                    if (two) {
                      return GridView.count(
                        crossAxisCount: 2,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                        childAspectRatio: 1.5,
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
          TextField(
            controller: _name,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'Restaurant Name'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  border: Border.all(color: TillColors.muted, style: BorderStyle.solid),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.image_outlined, color: TillColors.muted),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Recommended: 250×250px, B&W PNG.', style: TextStyle(color: TillColors.muted, fontSize: 12)),
              ),
            ],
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
    return _card(
      icon: Icons.print_outlined,
      title: 'Printer Configuration',
      child: Column(
        children: [
          TextField(
            controller: _customer,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'Customer Receipt Printer', hintText: 'tcp://192.168.1.50'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _kitchen,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'Kitchen Ticket Printer', hintText: 'tcp://192.168.1.51'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).testPrint();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Test print: $e')));
                }
              },
              icon: const Icon(Icons.settings, size: 16),
              label: const Text('Test Print All'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _networkCard(String pairing) {
    return _card(
      icon: Icons.wifi_tethering,
      title: 'Network & Pairing',
      child: Column(
        children: [
          _kv('Host LAN IP', _loaded?.lanIp ?? '—'),
          _kv('Port', '${_loaded?.port ?? 3000}'),
          const SizedBox(height: 12),
          if (pairing.isNotEmpty)
            QrImageView(data: pairing, size: 120),
          Text(pairing.isEmpty ? 'Host offline' : 'Scan to Pair Tablet', style: const TextStyle(color: TillColors.muted, fontSize: 12)),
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
