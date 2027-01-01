import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import 'presentation/admin/admin_shell.dart';
import 'presentation/calls/call_overlay.dart';
import 'presentation/auth/install_waiter_app_screen.dart';
import 'presentation/auth/waiter_on_desktop_screen.dart';

class TillSyncApp extends ConsumerWidget {
  const TillSyncApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Admin binary is for the counter PC only.
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      return MaterialApp(
        title: 'TillSync',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const InstallWaiterAppScreen(),
      );
    }

    ref.watch(syncControllerProvider);
    final session = ref.watch(sessionProvider);

    Widget home;
    if (!session.isPaired) {
      home = const HostSetupScreen();
    } else if (!session.isLoggedIn) {
      home = const LoginScreen();
    } else if (session.role == UserRole.admin) {
      home = const AdminShell();
    } else {
      home = const WaiterOnDesktopScreen();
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
        final page = child ?? const SizedBox.shrink();
        // Above the navigator, so a call also shows over open dialogs.
        return home is AdminShell ? CallOverlay(child: page) : page;
      },
      home: home,
    );
  }
}
