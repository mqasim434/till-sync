import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/manual_host_screen.dart';

class HostSetupScreen extends ConsumerStatefulWidget {
  const HostSetupScreen({super.key});

  @override
  ConsumerState<HostSetupScreen> createState() => _HostSetupScreenState();
}

class _HostSetupScreenState extends ConsumerState<HostSetupScreen> {
  bool _searching = true;
  bool _manual = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _discover());
  }

  Future<void> _discover() async {
    setState(() {
      _searching = true;
      _manual = false;
    });
    try {
      final found = await ref.read(discoveryProvider).discover();
      if (!mounted) return;
      if (found != null) {
        final api = ref.read(apiClientProvider)..setBaseUrl(found.baseUrl);
        if (await api.health()) {
          await ref.read(sessionProvider.notifier).setHost(found.baseUrl);
          return;
        }
      }
      setState(() {
        _searching = false;
        _manual = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _manual = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TillColors.canvas,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: _searching
                  ? const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Looking for tillsync-host on the LAN…'),
                      ],
                    )
                  : _manual
                      ? ManualHostScreen(onConnected: () {})
                      : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}
