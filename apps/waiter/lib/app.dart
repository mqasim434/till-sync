import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import 'presentation/auth/admin_on_tablet_screen.dart';
import 'presentation/waiter/waiter_license_gate.dart';
import 'presentation/waiter/waiter_shell.dart';

class TillSyncWaiterApp extends ConsumerWidget {
  const TillSyncWaiterApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep MaterialApp stable across login/logout so popup routes can finish
    // disposing without hitting a deactivated ancestor.
    return MaterialApp(
      title: 'TillSync Waiter',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) {
        ErrorWidget.builder = (details) {
          return Material(
            color: TsColors.surface,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Something went wrong.\n${details.exceptionAsString()}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: TsColors.danger),
                ),
              ),
            ),
          );
        };
        return child ?? const SizedBox.shrink();
      },
      home: const _WaiterAuthGate(),
    );
  }
}

class _WaiterAuthGate extends ConsumerWidget {
  const _WaiterAuthGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncControllerProvider);
    final session = ref.watch(sessionProvider);
    final license = ref.watch(licenseProvider);
    final modules = ref.watch(modulesProvider);
    final waiterOk = modules.any((m) => m.id == 'waiter' && m.isActive) ||
        license.modules.contains('waiter');

    if (!session.isPaired) {
      return const HostSetupScreen();
    }
    if (!waiterOk) {
      return const WaiterLicenseGate();
    }
    if (!session.isLoggedIn) {
      return const LoginScreen();
    }
    if (session.role == UserRole.admin) {
      return const AdminOnTabletScreen();
    }
    return const WaiterShell();
  }
}
