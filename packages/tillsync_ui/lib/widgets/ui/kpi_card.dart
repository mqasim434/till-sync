import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';
import 'till_card.dart';

class KpiCard extends StatelessWidget {
  const KpiCard({
    super.key,
    required this.label,
    required this.value,
    this.subline,
    this.positiveSubline = false,
  });

  final String label;
  final String value;
  final String? subline;
  final bool positiveSubline;

  @override
  Widget build(BuildContext context) {
    return TillCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TsText.label.copyWith(color: TsColors.textSecondary),
          ),
          const SizedBox(height: TsSpace.s8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TsText.h1Kpi,
          ),
          if (subline != null && subline!.isNotEmpty) ...[
            const SizedBox(height: TsSpace.s6),
            Text(
              subline!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TsText.caption.copyWith(
                color: positiveSubline ? TsPills.green.foreground : TsColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}