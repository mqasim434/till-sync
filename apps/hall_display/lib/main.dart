import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tillsyncAppId = TillSyncAppId.display;

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('[TillSync Display] FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[TillSync Display] Uncaught async error: $error\n$stack');
    return true;
  };

  if (!kIsWeb && Platform.isWindows) {
    try {
      await _configureDesktopWindow('TillSync Hall Display');
    } catch (e, st) {
      debugPrint('[TillSync Display] window_manager unavailable: $e\n$st');
    }
  }

  final prefs = await AppPrefs.init();
  final db = LocalDb();

  runApp(
    ProviderScope(
      overrides: [
        appPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        hostProcessProvider.overrideWithValue(NoOpHostProcess()),
      ],
      child: const TillSyncHallDisplayApp(),
    ),
  );
}

Future<void> _configureDesktopWindow(String title) async {
  await windowManager.ensureInitialized();
  final options = WindowOptions(
    size: const Size(1920, 1080),
    minimumSize: const Size(1024, 640),
    center: true,
    fullScreen: false,
    titleBarStyle: TitleBarStyle.normal,
    skipTaskbar: false,
    title: title,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
  });
}
