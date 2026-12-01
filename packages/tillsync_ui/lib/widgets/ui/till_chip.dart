import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class TillChip extends StatelessWidget {
  const TillChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? TsColors.textPrimary : TsColors.surfaceRaised,
      borderRadius: BorderRadius.circular(TsRadius.chip),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TsRadius.chip),
        child: Container(
          constraints: const BoxConstraints(minHeight: TsSize.touchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: TsSize.chipPadH,
            vertical: TsSize.chipPadV,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TsRadius.chip),
            border: selected ? null : Border.all(color: TsColors.border),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TsText.label.copyWith(
              color: selected ? Colors.white : TsColors.textBody,
            ),
          ),
        ),
      ),
    );
  }
}