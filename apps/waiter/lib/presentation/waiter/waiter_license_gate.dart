import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

/// Shown after pairing when the host license does not include the waiter module.
class WaiterLicenseGate extends ConsumerStatefulWidget {
  const WaiterLicenseGate({super.key});

  @override
  ConsumerState<WaiterLicenseGate> createState() => _WaiterLicenseGateState();
}

class _WaiterLicenseGateState extends ConsumerState<WaiterLicenseGate> {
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
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = isPhoneLayout(context) ? 20.0 : 32.0;
            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - pad * 2,
                  maxWidth: 420,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline, size: 48, color: AppColors.textMuted),
                      const SizedBox(height: 16),
                      const Text(
                        'Waiter app is not included in this license',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Ask the restaurant owner to import a license that includes Waiter, then reopen this app.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 24),
                      OutlinedButton(
                        onPressed: () => ref.read(sessionProvider.notifier).clearHost(),
                        child: const Text('Change host'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
