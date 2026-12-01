import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

enum TillButtonVariant { primary, secondary, dark, danger }

class TillButton extends StatelessWidget {
  const TillButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = TillButtonVariant.primary,
    this.icon,
    this.expanded = false,
    this.height = TsSize.buttonHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final TillButtonVariant variant;
  final IconData? icon;
  final bool expanded;
  final double height;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (variant) {
      TillButtonVariant.primary => (TsColors.accent, TsColors.onAccent, null as BorderSide?),
      TillButtonVariant.secondary => (
          TsColors.surfaceRaised,
          TsColors.textPrimary,
          const BorderSide(color: TsColors.borderInput),
        ),
      TillButtonVariant.dark => (TsColors.textPrimary, Colors.white, null),
      TillButtonVariant.danger => (
          TsColors.surfaceRaised,
          TsColors.danger,
          const BorderSide(color: TsColors.borderInput),
        ),
    };

    final child = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: TsSpace.s8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TsText.bodyStrong.copyWith(color: fg),
          ),
        ),
      ],
    );

    return SizedBox(
      height: height,
      width: expanded ? double.infinity : null,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(TsRadius.button),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(TsRadius.button),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: TsSpace.s16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(TsRadius.button),
              border: border == null ? null : Border.fromBorderSide(border),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}