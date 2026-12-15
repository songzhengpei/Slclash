import 'package:flutter/material.dart';

import 'sheet_glass_scope.dart';
import 'surge/surge_theme_extension.dart';

Color sheetMenuTypeColor(BuildContext context, {required bool selected}) {
  final surge = SurgeTheme.of(context);
  final secondary = surge.textSecondary;
  if (!selected ||
      !SheetGlassScope.of(context) ||
      Theme.of(context).brightness != Brightness.dark ||
      secondary.computeLuminance() >= .62) {
    return secondary;
  }
  return Color.lerp(secondary, surge.textPrimary, .38)!;
}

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
  if (accent != null) {
    // Only the outline carries the selection hue. Ease it back for
    // monochrome schemes whose primary is pure white or black.
    final luminance = accent.computeLuminance();
    final strength = dark ? luminance : 1 - luminance;
    return BoxDecoration(
      borderRadius: radius,
      border: Border.all(
        width: borderWidth,
        color: accent.withValues(alpha: .42 - .16 * strength * strength),
      ),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, .18, .56, 1],
        colors: [
          Colors.white.withValues(alpha: dark ? .22 : .88),
          Colors.white.withValues(alpha: dark ? .16 : .78),
          Colors.white.withValues(alpha: dark ? .135 : .72),
          Colors.white.withValues(alpha: dark ? .11 : .62),
        ],
      ),
    );
  }
  final base = Colors.white.withValues(alpha: dark ? 0.07 : 0.34);
  return BoxDecoration(
    borderRadius: radius,
    border: Border.all(
      width: borderWidth,
      color: Colors.white.withValues(alpha: dark ? 0.17 : 0.68),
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
        Colors.white.withValues(alpha: base.a * 0.72),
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
