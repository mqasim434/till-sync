import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

class TillTextField extends StatelessWidget {
  const TillTextField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.enabled = true,
    this.obscureText = false,
    this.keyboardType,
    this.maxLength,
    this.maxLines = 1,
    this.onChanged,
    this.inputFormatters,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final bool enabled;
  final bool obscureText;
  final TextInputType? keyboardType;
  final int? maxLength;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: TsText.label),
        const SizedBox(height: TsSpace.s6),
        SizedBox(
          height: maxLines == 1 ? TsSize.inputHeight : null,
          child: TextField(
            controller: controller,
            enabled: enabled,
            obscureText: obscureText,
            keyboardType: keyboardType,
            maxLength: maxLength,
            maxLines: maxLines,
            onChanged: onChanged,
            inputFormatters: inputFormatters,
            style: TsText.body,
            cursorColor: TsColors.accent,
            decoration: InputDecoration(
              hintText: hint,
              counterText: '',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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