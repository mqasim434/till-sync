import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/host/host_process.dart';
import 'data/local_db/local_db.dart';
import 'data/prefs/app_prefs.dart';
import 'device.dart';
import 'providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('[TillSync] FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[TillSync] Uncaught async error: $error\n$stack');
    return true; // keep the UI process alive
  };

  final prefs = await AppPrefs.init();
  final db = LocalDb();
  // Existing tablet databases may still hold months of synced orders.
  // Keep today and unsynced rows; leave history on the host/admin.
  if (isWaiterDevice) {
    final businessDay = prefs.readBusinessDay();
    await db.pruneTabletOrdersToToday(
      businessDayStartedAt: businessDay?.current.startedAt,
    );
  }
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
