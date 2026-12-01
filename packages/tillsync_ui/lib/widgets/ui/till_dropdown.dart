import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class TillDropdown<T> extends StatelessWidget {
  const TillDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.itemLabel,
  });

  final String label;
  final T? value;
  final List<T> items;
  final ValueChanged<T?> onChanged;
  final String Function(T value)? itemLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: TsText.label),
        const SizedBox(height: TsSpace.s6),
        SizedBox(
          height: TsSize.inputHeight,
          child: DropdownButtonFormField<T>(
            value: value,
            items: [
              for (final item in items)
                DropdownMenuItem(
                  value: item,
                  child: Text(
                    itemLabel?.call(item) ?? '$item',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TsText.body,
                  ),
                ),
            ],
            onChanged: onChanged,
            style: TsText.body,
            iconEnabledColor: TsColors.textMuted,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              filled: true,
              fillColor: TsColors.surfaceRaised,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TsRadius.input),
                borderSide: const BorderSide(color: TsColors.borderInput),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TsRadius.input),
                borderSide: const BorderSide(color: TsColors.borderInput),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TsRadius.input),
                borderSide: const BorderSide(color: TsColors.accent, width: 1.5),
              ),
            ),
          ),
        ),
      ],
    );
  }
}