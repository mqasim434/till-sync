import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';
import '../shared_widgets/app_logo.dart';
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
      // On the admin laptop, start the local host first, then pair to it.
      try {
        final host = ref.read(hostProcessProvider);
        if (host.isDesktopHostMachine) {
          final ok = await host.ensureRunning();
          debugPrint(
            '[TillSync] Host ensureRunning=$ok error=${host.lastError} '
            'dir=${host.lastServerDir} node=${host.lastNodePath}',
          );
          if (ok) {
            final health = await ref.read(discoveryProvider).fetchHealth(host.localBaseUrl);
            if (health != null && health.ok) {
              await ref.read(sessionProvider.notifier).setHost(
                    host.localBaseUrl,
                    hostId: health.hostId,
                  );
              return;
            }
          }
        }
      } catch (e, st) {
        debugPrint('[TillSync] Host bootstrap error: $e\n$st');
      }

      final found = await ref.read(discoveryProvider).discover();
      if (!mounted) return;
      if (found != null) {
        final health = await ref.read(discoveryProvider).fetchHealth(found.baseUrl);
        if (health != null && health.ok) {
          await ref.read(sessionProvider.notifier).setHostEndpoint(
                HostEndpoint(
                  host: found.host,
                  port: found.port,
                  hostId: health.hostId ?? found.hostId,
                ),
              );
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
                        AppLogo.hero(heroTag: 'app-logo'),
                        SizedBox(height: 24),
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
