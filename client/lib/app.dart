import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'domain/models/models.dart';
import 'device.dart';
import 'presentation/admin/admin_shell.dart';
import 'presentation/auth/admin_on_tablet_screen.dart';
import 'presentation/auth/host_setup_screen.dart';
import 'presentation/auth/login_screen.dart';
import 'presentation/auth/waiter_on_desktop_screen.dart';
import 'presentation/waiter/waiter_shell.dart';
import 'providers.dart';
import 'ui/theme/app_colors.dart';
import 'ui/theme/app_theme.dart' as ui_theme;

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
      // Temporary: waiters only on phone/tablet.
      home = isWaiterDevice ? const WaiterShell() : const WaiterOnDesktopScreen();
    }

    return MaterialApp(
      title: 'TillSync',
      debugShowCheckedModeBanner: false,
      theme: ui_theme.AppTheme.light(),
      builder: (context, child) {
        ErrorWidget.builder = (details) {
          return Material(
            color: AppColors.background,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Something went wrong.\n${details.exceptionAsString()}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.danger),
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
