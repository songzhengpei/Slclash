import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:flutter/material.dart';

({Color foreground, Color background}) nodeDelayBadgeColors(
  BuildContext context, {
  required Color accent,
  required bool selected,
}) {
  final tint = accent.withValues(alpha: .1);
  if (!SheetGlassScope.of(context)) {
    return (foreground: accent, background: tint);
  }

  // The layered sheet can scroll over arbitrary content. Recreate the row
  // tint on an opaque base so only the badge has a stable contrast target.
  final scheme = Theme.of(context).colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  final base = dark ? const Color(0xFF363636) : const Color(0xFFEEEEEE);
  final row = selected ? Color.lerp(base, scheme.primary, .16)! : base;
  final background = Color.alphaBlend(tint, row);
  final luminance = background.computeLuminance() + .05;
  final endpoint = dark ? Colors.white : Colors.black;
  // Keep the delay hue and leave headroom for 8-bit rounding.
  for (var step = 0; step < 20; step++) {
    final ink = Color.lerp(accent, endpoint, step / 20)!;
    final value = ink.computeLuminance() + .05;
    if ((dark ? value / luminance : luminance / value) >= 5) {
      return (foreground: ink, background: background);
    }
  }
  return (foreground: endpoint, background: background);
}
