import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';

import 'presentation/display/display_license_gate.dart';
import 'presentation/display/display_pair_screen.dart';
import 'presentation/display/hall_display_screen.dart';

class TillSyncHallDisplayApp extends ConsumerStatefulWidget {
  const TillSyncHallDisplayApp({super.key});

  @override
  ConsumerState<TillSyncHallDisplayApp> createState() =>
      _TillSyncHallDisplayAppState();
}

class _TillSyncHallDisplayAppState extends ConsumerState<TillSyncHallDisplayApp> {
  String? _bootstrappedHost;

  Future<void> _bootstrapHost(DeviceSession session) async {
    final host = session.hostBaseUrl;
    if (host == null || host.isEmpty || host == _bootstrappedHost) return;
    _bootstrappedHost = host;
    final api = ref.read(apiClientProvider)..setBaseUrl(host);
    if (session.displayToken != null) {
      api.setDisplayToken(session.displayToken);
    }
    try {
      await ref.read(licenseProvider.notifier).refresh();
      await ref.read(modulesProvider.notifier).refresh();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final license = ref.watch(licenseProvider);
    final modules = ref.watch(modulesProvider);
    if (session.isPaired) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrapHost(session));
    }
    final modulesLoaded = modules.isNotEmpty;
    final displayOk = !modulesLoaded ||
        modules.any((m) => m.id == 'hall_display' && m.isActive) ||
        license.modules.contains('hall_display');

    Widget home;
    if (!session.isPaired) {
      home = const HostSetupScreen();
    } else if (!displayOk) {
      home = const DisplayLicenseGate();
    } else if (!session.isDisplayPaired) {
      home = const DisplayPairScreen();
    } else {
      home = const HallDisplayScreen();
    }

    return MaterialApp(
      title: 'TillSync Display',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home,
    );
  }
}
