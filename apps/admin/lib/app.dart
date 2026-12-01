import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import 'presentation/admin/admin_shell.dart';
import 'presentation/auth/admin_on_tablet_screen.dart';
import 'presentation/auth/host_setup_screen.dart';
import 'presentation/auth/login_screen.dart';
import 'presentation/auth/waiter_on_desktop_screen.dart';
import 'presentation/waiter/waiter_shell.dart';

class TillSyncApp extends ConsumerWidget {
  const TillSyncApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncControllerProvider);
    final session = ref.watch(sessionProvider);

    Widget home;
    if (!session.isPaired) {
      home = const HostSetupScreen();
    } else if (!session.isLoggedIn) {
      home = const LoginScreen();
    } else if (session.role == UserRole.admin) {
      home = isWaiterDevice ? const AdminOnTabletScreen() : const AdminShell();
    } else {
      home = isWaiterDevice
          ? const WaiterShell()
          : const WaiterOnDesktopScreen();
    }

    return MaterialApp(
      title: 'TillSync',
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
      home: home,
    );
  }
}