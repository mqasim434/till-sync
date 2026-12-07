import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class QtyStepper extends StatelessWidget {
  const QtyStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 999,
    this.compact = false,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;

  /// false = desktop 28px controls; true = tablet 36px.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 36.0 : 28.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Btn(
          icon: LucideIcons.minus,
          size: size,
          onTap: value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TsText.bodyStrong.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        _Btn(
          icon: LucideIcons.plus,
          size: size,
          onTap: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}

class _Btn extends StatelessWidget {
  const _Btn({required this.icon, required this.size, this.onTap});

  final IconData icon;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: TsColors.surfaceRaised,
      borderRadius: BorderRadius.circular(TsRadius.button),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TsRadius.button),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TsRadius.button),
            border: Border.all(color: TsColors.borderInput),
          ),
          child: Icon(
            icon,
            size: size * 0.45,
            color: onTap == null ? TsColors.textMuted : TsColors.textPrimary,
          ),
        ),
      ),
    );
  }
}