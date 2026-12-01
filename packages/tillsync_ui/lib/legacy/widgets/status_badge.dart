import 'package:flutter/material.dart';

import 'package:tillsync_ui/legacy/theme/app_colors.dart';

enum StatusBadgeKind {
  open,
  unpaid,
  paid,
  cancelled,
  occupied,
  waitingToSync,
  free,
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.kind,
    this.label,
  });

  final StatusBadgeKind kind;
  final String? label;

  static StatusBadgeKind? fromOrderFlags({
    required bool cancelled,
    required bool paid,
    required bool billPrinted,
    bool waitingToSync = false,
  }) {
    if (waitingToSync) return StatusBadgeKind.waitingToSync;
    if (cancelled) return StatusBadgeKind.cancelled;
    if (paid) return StatusBadgeKind.paid;
    if (billPrinted) return StatusBadgeKind.unpaid;
    return StatusBadgeKind.open;
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg, text) = switch (kind) {
      StatusBadgeKind.open => (AppColors.warningBg, AppColors.warningText, 'Open'),
      StatusBadgeKind.unpaid => (AppColors.infoBg, AppColors.info, 'Unpaid · billed'),
      StatusBadgeKind.paid => (AppColors.successBg, AppColors.successText, 'Paid'),
      StatusBadgeKind.cancelled => (AppColors.neutralBadgeBg, AppColors.neutralBadgeText, 'Cancelled'),
      StatusBadgeKind.occupied => (AppColors.dangerBg, AppColors.dangerText, 'Occupied'),
      StatusBadgeKind.waitingToSync => (AppColors.warningBg, AppColors.warningText, 'Waiting to sync'),
      StatusBadgeKind.free => (AppColors.successBg, AppColors.successText, 'Free'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label ?? text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}