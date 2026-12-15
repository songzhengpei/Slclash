import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

InputDecoration urlImportDecoration(
  BuildContext context, {
  required String hintText,
}) {
  final input = surgeInputDecoration(context, hintText: hintText);
  if (!SheetGlassScope.of(context)) return input;

  final surge = SurgeTheme.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final hint = dark
      ? Color.lerp(surge.textSecondary, surge.textPrimary, 0.16)
      : surge.textSecondary;
  final border = input.enabledBorder!;
  return input.copyWith(
    hintStyle: input.hintStyle?.copyWith(color: hint),
    enabledBorder: dark
        ? border
        : border.copyWith(
            borderSide: border.borderSide.copyWith(
              color: const Color(0x24000000),
            ),
          ),
  );
}
