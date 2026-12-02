import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import 'presentation/kitchen/kitchen_display_screen.dart';
import 'presentation/kitchen/kitchen_license_gate.dart';

class TillSyncKitchenApp extends ConsumerWidget {
  const TillSyncKitchenApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncControllerProvider);
    final session = ref.watch(sessionProvider);
    final license = ref.watch(licenseProvider);
    final modules = ref.watch(modulesProvider);
    final kitchenOk = modules.any((m) => m.id == 'kitchen' && m.isActive) ||
        license.modules.contains('kitchen');

    Widget home;
    if (!session.isPaired) {
      home = const HostSetupScreen();
    } else if (!kitchenOk) {
      home = const KitchenLicenseGate();
    } else if (!session.isLoggedIn) {
      home = const LoginScreen();
    } else if (session.role == UserRole.kitchen || session.role == UserRole.admin) {
      home = const KitchenDisplayScreen();
    } else {
      home = Scaffold(
        backgroundColor: TsColors.kdsBg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Sign in with a kitchen PIN',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: () => ref.read(sessionProvider.notifier).logout(),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return MaterialApp(
      title: 'TillSync Kitchen',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home,
    );
  }
}
