import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tillsyncAppId = TillSyncAppId.kitchen;

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('[TillSync Kitchen] FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[TillSync Kitchen] Uncaught async error: $error\n$stack');
    return true;
  };

  final prefs = await AppPrefs.init();
  final db = LocalDb();

  runApp(
    ProviderScope(
      overrides: [
        appPrefsProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        hostProcessProvider.overrideWithValue(NoOpHostProcess()),
      ],
      child: const TillSyncKitchenApp(),
    ),
  );
}
