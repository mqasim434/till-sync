import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../theme/app_colors.dart';

/// Sync / host status chip wired to [connectionStatusProvider].
class ConnectionChip extends ConsumerWidget {
  const ConnectionChip({super.key, this.onOpenOutbox});

  /// Optional custom handler; default retries failed outbox when unreachable/failed.
  final VoidCallback? onOpenOutbox;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(connectionStatusProvider);

    late final Color bg;
    late final Color fg;
    late final Color dot;
    late final String label;
    late final bool tappable;

    if (snapshot.link != LinkState.online || snapshot.failedCount > 0) {
      bg = AppColors.dangerBg;
      fg = AppColors.dangerText;
      dot = AppColors.danger;
      label = snapshot.failedCount > 0
          ? 'Host unreachable · retry'
          : (snapshot.link == LinkState.connecting
              ? 'Connecting…'
              : 'Host unreachable · retry');
      tappable = true;
    } else if (snapshot.pendingCount > 0) {
      bg = AppColors.warningBg;
      fg = AppColors.warningText;
      dot = AppColors.warning;
      label = '${snapshot.pendingCount} waiting to sync';
      tappable = true;
    } else {
      bg = AppColors.successBg;
      fg = AppColors.successText;
      dot = const Color(0xFF16A34A);
      label = 'Host online · 0 pending';
      tappable = false;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: tappable
            ? () {
                if (onOpenOutbox != null) {
                  onOpenOutbox!();
                  return;
                }
                ref.read(syncControllerProvider).retryFailed();
              }
            : null,
        borderRadius: BorderRadius.circular(17),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(17),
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
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
