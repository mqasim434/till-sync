import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

enum StatusPillTone { green, blue, amber, purple, red, gray }

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.tone = StatusPillTone.gray,
  });

  final String label;
  final StatusPillTone tone;

  TsPillColors get _colors => switch (tone) {
        StatusPillTone.green => TsPills.green,
        StatusPillTone.blue => TsPills.blue,
        StatusPillTone.amber => TsPills.amber,
        StatusPillTone.purple => TsPills.purple,
        StatusPillTone.red => TsPills.red,
        StatusPillTone.gray => TsPills.gray,
      };

  @override
  Widget build(BuildContext context) {
    final c = _colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.background,
        borderRadius: BorderRadius.circular(TsRadius.chip),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: TsText.captionStrong.copyWith(color: c.foreground),
      ),
    );
  }
}