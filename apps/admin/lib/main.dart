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
      await _configureDesktopWindow();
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

/// Desktop chrome. Uses [WindowManager.waitUntilReadyToShow] so native window
/// APIs are not called before the HWND is ready (calling early can crash).
///
/// That helper unmaximizes first; we pass a large [WindowOptions.size] so the
/// restore size stays desktop-like, then maximize again in the callback.
Future<void> _configureDesktopWindow() async {
  await windowManager.ensureInitialized();

  const options = WindowOptions(
    size: Size(1920, 1080),
    minimumSize: Size(1280, 720),
    center: true,
    fullScreen: false,
    titleBarStyle: TitleBarStyle.hidden,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    title: kBrandName,
  );

  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setFullScreen(false);
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
  });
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
