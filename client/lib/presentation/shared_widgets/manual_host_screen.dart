import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/discovery_service.dart';
import '../../device.dart';
import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../ui/theme/app_colors.dart';
import 'host_qr_scan_screen.dart';

class ManualHostScreen extends ConsumerStatefulWidget {
  const ManualHostScreen({
    super.key,
    this.onConnected,
    this.onSearchAgain,
  });

  final VoidCallback? onConnected;
  final VoidCallback? onSearchAgain;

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
    if (widget.onSearchAgain != null) {
      widget.onSearchAgain!();
      return;
    }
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

  ButtonStyle get _outline => OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        side: const BorderSide(color: AppColors.borderStrong),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Connect to your counter',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isWaiterDevice
              ? 'This device needs to pair once with the TillSync host on the counter PC. It works without internet, on the same Wi-Fi.'
              : 'Auto-discovery did not find a TillSync host. Try again, or type the counter PC IP.',
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: AppColors.textSubtle,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 22),
        const Row(
          children: [
            Expanded(child: Divider(color: AppColors.border)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Not listed? Connect manually',
                style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
              ),
            ),
            Expanded(child: Divider(color: AppColors.border)),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Host address',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9a-zA-Z.:/_?=&\-]')),
                ],
                decoration: InputDecoration(
                  hintText: '192.168.1.20 or 192.168.1.20:3000',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.borderStrong),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.primary, width: 2),
                  ),
                ),
                style: const TextStyle(fontFamily: 'Inter', fontSize: 14),
                onSubmitted: (_) => _connect(),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: _busy ? null : () => _connect(),
              style: _outline.copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(
                      'Connect',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
                    ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(
              fontFamily: 'Inter',
              color: AppColors.danger,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _autoDiscover,
                icon: const Icon(Icons.wifi_find, size: 18),
                label: const Text('Search again'),
                style: _outline,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _scanQr,
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('Scan host QR'),
                style: _outline,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Find the QR in Settings › Network and pairing on the counter PC. On the counter PC itself, the host starts automatically.',
          style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSubtle),
        ),
      ],
    );
  }
}
