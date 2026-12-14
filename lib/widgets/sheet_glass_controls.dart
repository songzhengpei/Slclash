import 'package:flutter/material.dart';

import 'sheet_glass_scope.dart';

// The sheet already blurs the backdrop. Only tint the control's painted
// surface so scrolling never adds filters or fades text and icons.
BoxDecoration? sheetGlassDecoration(
  BuildContext context, {
  required BorderRadius radius,
  required double borderWidth,
  Color? accent,
}) {
  if (!SheetGlassScope.of(context)) return null;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final tint = accent ?? Colors.white;
  final base = tint.withValues(
    alpha: accent != null ? (dark ? 0.24 : 0.17) : (dark ? 0.07 : 0.34),
  );
  return BoxDecoration(
    borderRadius: radius,
    border: Border.all(
      width: borderWidth,
      color:
          accent?.withValues(alpha: 0.52) ??
          Colors.white.withValues(alpha: dark ? 0.17 : 0.68),
    ),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0, 0.06, 0.56, 1],
      colors: [
        Color.alphaBlend(
          Colors.white.withValues(alpha: dark ? 0.20 : 0.57),
          base,
        ),
        Color.alphaBlend(
          Colors.white.withValues(alpha: dark ? 0.05 : 0.18),
          base,
        ),
        base,
        tint.withValues(alpha: base.a * 0.72),
      ],
    ),
  );
}

BoxDecoration? sheetGlassActionDecoration(
  BuildContext context, {
  required BorderRadius radius,
  required double borderWidth,
}) {
  final glass = sheetGlassDecoration(
    context,
    radius: radius,
    borderWidth: borderWidth,
  );
  if (glass == null) return null;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return glass.copyWith(
    border: Border.all(
      width: borderWidth,
      color: dark ? const Color(0x52FFFFFF) : const Color(0x33000000),
    ),
    boxShadow: const [
      BoxShadow(color: Color(0x10000000), blurRadius: 3, offset: Offset(0, 1)),
    ],
  );
}

// Let InputDecorator own the outline so validation messages remain outside
// the glass and focus/error borders retain their normal animation.
InputDecoration sheetGlassInput(BuildContext context, InputDecoration input) {
  if (!SheetGlassScope.of(context)) return input;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final border = input.enabledBorder;
  return input.copyWith(
    fillColor: Colors.white.withValues(alpha: dark ? 0.09 : 0.40),
    enabledBorder: border?.copyWith(
      borderSide: border.borderSide.copyWith(
        color: Colors.white.withValues(alpha: dark ? 0.21 : 0.76),
      ),
    ),
  );
}
