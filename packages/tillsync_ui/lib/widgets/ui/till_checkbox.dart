import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class TillCheckbox extends StatelessWidget {
  const TillCheckbox({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(TsRadius.button),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: TsSize.touchTarget),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: value,
                onChanged: onChanged,
                activeColor: TsColors.accent,
                checkColor: TsColors.onAccent,
                side: const BorderSide(color: TsColors.borderInput, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
            ),
            const SizedBox(width: TsSpace.s10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TsText.label,
              ),
            ),
          ],
        ),
      ),
    );
  }
}