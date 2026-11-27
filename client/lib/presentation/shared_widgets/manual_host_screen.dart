import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/discovery_service.dart';
import '../../device.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import 'app_logo.dart';
import 'host_qr_scan_screen.dart';

class ManualHostScreen extends ConsumerStatefulWidget {
  const ManualHostScreen({super.key, this.onConnected});

  final VoidCallback? onConnected;

  @override
  ConsumerState<ManualHostScreen> createState() => _ManualHostScreenState();
}

class _ManualHostScreenState extends ConsumerState<ManualHostScreen> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _connect([String? override]) async {
    final input = (override ?? _controller.text).trim();
    if (input.isEmpty) {
      setState(() => _error = 'Scan the pairing QR, or enter the host IP.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final discovery = DiscoveryService();
      final endpoint = discovery.parseManual(input);
      if (override != null) {
        _controller.text = '${endpoint.host}:${endpoint.port}';
      }
      final health = await discovery.fetchHealth(endpoint.baseUrl);
      if (health == null || !health.ok) {
        throw StateError('health failed');
      }
      final resolved = HostEndpoint(
        host: endpoint.host,
        port: endpoint.port,
        hostId: health.hostId ?? endpoint.hostId,
      );
      await ref.read(sessionProvider.notifier).setHostEndpoint(resolved);
      widget.onConnected?.call();
    } catch (_) {
      setState(
        () => _error =
            'Could not reach host. Check Wi‑Fi, then scan the QR again or enter the IP.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanQr() async {
    if (_busy) return;
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const HostQrScanScreen()),
    );
    if (!mounted || raw == null || raw.isEmpty) return;
    await _connect(raw);
  }

  Future<void> _autoDiscover() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await ref.read(discoveryProvider).discover(
            timeout: const Duration(seconds: 6),
          );
      if (found == null) {
        setState(() => _error = 'No TillSync host found on this Wi‑Fi. Scan the QR instead.');
        return;
      }
      await ref.read(sessionProvider.notifier).setHostEndpoint(found);
      widget.onConnected?.call();
    } catch (_) {
      setState(() => _error = 'Discovery failed. Scan the pairing QR instead.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: AppLogo(size: 88, heroTag: 'app-logo')),
        const SizedBox(height: 16),
        const Text(
          'Connect to host',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          isWaiterDevice
              ? 'The app finds the counter PC automatically when the IP changes. '
                  'Scan the pairing QR only for first setup, or if auto-connect fails.'
              : 'Auto-discovery did not find a TillSync host. Try again, or type the counter PC IP.',
          style: const TextStyle(color: TillColors.muted, height: 1.4),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _busy ? null : _autoDiscover,
          icon: const Icon(Icons.wifi_find, size: 20),
          label: const Text('Find host on Wi‑Fi'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
        if (isWaiterDevice) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _scanQr,
            icon: const Icon(Icons.qr_code_scanner, size: 20),
            label: const Text('Scan host QR (last resort)'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
        const SizedBox(height: 16),
        const Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('or enter manually', style: TextStyle(color: TillColors.muted)),
            ),
            Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _controller,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9a-zA-Z.:/_?=&\-]')),
          ],
          decoration: const InputDecoration(
            hintText: '192.168.1.20 or 192.168.1.20:3000',
            prefixIcon: Icon(Icons.lan_outlined),
          ),
          onSubmitted: (_) => _connect(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(
              color: TillColors.danger,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : () => _connect(),
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white,
                  ),
                )
              : const Text('Connect'),
        ),
      ],
    );
  }
}
