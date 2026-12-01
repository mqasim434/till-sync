import 'package:flutter/material.dart';

import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/legacy/theme/app_colors.dart';

/// Currency amount with Inter tabular figures.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.cents, {
    super.key,
    this.currency = 'PKR',
    this.style,
    this.color,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w600,
  });

  final int cents;
  final String currency;
  final TextStyle? style;
  final Color? color;
  final double fontSize;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    return Text(
      Money.format(cents, currency),
      style: (style ?? const TextStyle()).copyWith(
        fontFamily: 'Inter',
        package: 'tillsync_ui',
        fontSize: style?.fontSize ?? fontSize,
        fontWeight: style?.fontWeight ?? fontWeight,
        color: color ?? style?.color ?? AppColors.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}