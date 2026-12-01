import 'package:flutter/material.dart';

import 'package:tillsync_ui/legacy/theme/app_colors.dart';

enum TableChipState { free, occupied, selected }

class TableChip extends StatelessWidget {
  const TableChip({
    super.key,
    required this.label,
    required this.state,
    this.onTap,
  });

  final String label;
  final TableChipState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final locked = state == TableChipState.occupied;
    final selected = state == TableChipState.selected;

    final Color bg;
    final Color fg;
    final Color border;
    if (selected) {
      bg = AppColors.primaryTint;
      fg = AppColors.primary;
      border = AppColors.primary;
    } else if (locked) {
      bg = AppColors.dangerBg;
      fg = AppColors.dangerText;
      border = AppColors.dangerBg;
    } else {
      bg = AppColors.surface;
      fg = AppColors.text;
      border = AppColors.borderStrong;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: locked ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: border,
                width: selected ? 2 : 1,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}