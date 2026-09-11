import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../../theme/app_theme.dart';

class ConnectionStatusBar extends ConsumerWidget {
  const ConnectionStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(connectionStatusProvider);

    late final Color dot;
    late final String label;

    if (snapshot.failedCount > 0) {
      dot = TillColors.danger;
      label = 'Sync failed — ${snapshot.failedCount} need attention';
    } else if (snapshot.link == LinkState.connecting) {
      dot = TillColors.primarySoft;
      label = 'Connecting…';
    } else if (snapshot.link != LinkState.online) {
      dot = TillColors.amber;
      label = snapshot.pendingCount == 0 ? 'Offline' : 'Offline — ${snapshot.pendingCount} pending';
    } else if (snapshot.pendingCount > 0) {
      dot = TillColors.primarySoft;
      label = 'Syncing — ${snapshot.pendingCount} pending';
    } else {
      dot = TillColors.success;
      label = 'Synced';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: snapshot.failedCount > 0 ? () => ref.read(syncControllerProvider).retryFailed() : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFFE6E8EA),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x4DC6C6CD)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: TillColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
