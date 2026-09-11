import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/discovery_service.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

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

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final endpoint = DiscoveryService().parseManual(_controller.text);
      final api = ref.read(apiClientProvider)..setBaseUrl(endpoint.baseUrl);
      final ok = await api.health();
      if (!ok) throw StateError('health failed');
      await ref.read(sessionProvider.notifier).setHost(endpoint.baseUrl);
      widget.onConnected?.call();
    } catch (_) {
      setState(() => _error = 'Could not reach host. Check the IP and that the host is running.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Enter host IP',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'mDNS did not find a TillSync host. Type the counter computer’s IP address.',
          style: TextStyle(color: TillColors.muted, height: 1.4),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _controller,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9a-zA-Z.:/]'))],
          decoration: const InputDecoration(
            hintText: '192.168.1.20 or 192.168.1.20:3000',
            prefixIcon: Icon(Icons.lan_outlined),
          ),
          onSubmitted: (_) => _connect(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: TillColors.danger, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                )
              : const Text('Connect'),
        ),
      ],
    );
  }
}
