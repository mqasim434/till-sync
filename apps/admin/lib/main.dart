import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'data/host/host_process.dart';
import 'package:tillsync_core/tillsync_core.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tillsyncAppId = TillSyncAppId.admin;

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('[TillSync] FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[TillSync] Uncaught async error: $error\n$stack');
    return true; // keep the UI process alive
  };

  if (!kIsWeb && Platform.isWindows) {
    try {
      await windowManager.ensureInitialized();
      const options = WindowOptions(
        fullScreen: true,
        titleBarStyle: TitleBarStyle.hidden,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.setTitle(kBrandName);
        await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
        await windowManager.setFullScreen(true);
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (e, st) {
      // Native plugins only load after a full stop/rebuild — don't block app start.
      debugPrint(
        '[TillSync] window_manager unavailable (full restart needed): $e\n$st',
      );
    }
  }

  final prefs = await AppPrefs.init();
  final db = LocalDb();
  final host = HostProcessService();

  // Always open the UI first. Host start runs in the background so a missing
  // Node install / console spawn never blocks or flashes over the app window.
  if (host.isDesktopHostMachine) {
    host.startWatchdog();
    unawaited(_bootstrapHost(host, prefs));
  }

  runApp(
    ProviderScope(
      overrides: [
        appPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        hostProcessProvider.overrideWithValue(host),
      ],
      child: const TillSyncApp(),
    ),
  );
}

Future<void> _bootstrapHost(HostProcessService host, AppPrefs prefs) async {
  try {
    final ok = await host.ensureRunning();
    if (ok) {
      final current = prefs.read();
      if (current.hostBaseUrl == null || current.hostBaseUrl!.isEmpty) {
        await prefs.save(current.copyWith(hostBaseUrl: host.localBaseUrl));
      }
    } else if (host.lastError != null) {
      debugPrint('[TillSync] Host auto-start: ${host.lastError}');
    }
  } catch (e, st) {
    debugPrint('[TillSync] Host auto-start failed: $e\n$st');
  }
}
