import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class TillCard extends StatelessWidget {
  const TillCard({
    super.key,
    required this.child,
    this.padding,
    this.selected = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding ?? const EdgeInsets.all(TsSpace.cardPadding),
      decoration: BoxDecoration(
        color: TsColors.surfaceRaised,
        borderRadius: BorderRadius.circular(TsRadius.card),
        border: Border.all(
          color: selected ? TsColors.selectedBorder : TsColors.borderCard,
        ),
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TsRadius.card),
        child: card,
      ),
    );
  }
}