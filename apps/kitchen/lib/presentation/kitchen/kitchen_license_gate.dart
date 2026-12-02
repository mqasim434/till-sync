import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

class KitchenLicenseGate extends ConsumerStatefulWidget {
  const KitchenLicenseGate({super.key});

  @override
  ConsumerState<KitchenLicenseGate> createState() => _KitchenLicenseGateState();
}

class _KitchenLicenseGateState extends ConsumerState<KitchenLicenseGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final session = ref.read(sessionProvider);
      if (session.hostBaseUrl != null) {
        ref.read(apiClientProvider).setBaseUrl(session.hostBaseUrl!);
      }
      await ref.read(licenseProvider.notifier).refresh();
      await ref.read(modulesProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TsColors.kdsBg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 48, color: Colors.white70),
                  const SizedBox(height: 16),
                  const Text(
                    'Kitchen app is not included in this license',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Ask the restaurant owner to import a license that includes Kitchen, then reopen this app.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 24),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                    onPressed: () => ref.read(sessionProvider.notifier).clearHost(),
                    child: const Text('Change host'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
