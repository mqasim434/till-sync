import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/models.dart';
import '../../providers.dart';
import '../theme/app_colors.dart';

/// Sync / host status chip wired to [connectionStatusProvider].
class ConnectionChip extends ConsumerWidget {
  const ConnectionChip({super.key, this.onOpenOutbox, this.compact = false});

  /// Optional custom handler; default retries failed outbox when unreachable/failed.
  final VoidCallback? onOpenOutbox;

  /// Shorter labels for phone headers (e.g. "Online", "1 to sync").
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(connectionStatusProvider);

    late final Color bg;
    late final Color fg;
    late final Color dot;
    late final String label;
    late final bool tappable;

    if (snapshot.link != LinkState.online) {
      bg = AppColors.dangerBg;
      fg = AppColors.dangerText;
      dot = AppColors.danger;
      label = compact
          ? 'Retry'
          : (snapshot.link == LinkState.connecting
              ? 'Connecting…'
              : 'Host unreachable · retry');
      tappable = true;
    } else if (snapshot.failedCount > 0) {
      bg = AppColors.dangerBg;
      fg = AppColors.dangerText;
      dot = AppColors.danger;
      final failed = snapshot.failedCount;
      label = compact
          ? (failed == 1 ? '1 failed' : '$failed failed')
          : (failed == 1 ? '1 failed order · retry' : '$failed failed orders · retry');
      tappable = true;
    } else if (snapshot.pendingCount > 0) {
      bg = AppColors.warningBg;
      fg = AppColors.warningText;
      dot = AppColors.warning;
      label = compact
          ? '${snapshot.pendingCount} to sync'
          : '${snapshot.pendingCount} waiting to sync';
      tappable = true;
    } else {
      bg = AppColors.successBg;
      fg = AppColors.successText;
      dot = const Color(0xFF16A34A);
      label = compact ? 'Online' : 'Host online · 0 pending';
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
          height: compact ? 30 : 34,
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(17),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: compact ? 7 : 8,
                height: compact ? 7 : 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              SizedBox(width: compact ? 6 : 8),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: compact ? 12 : 13,
                  fontWeight: FontWeight.w600,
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
