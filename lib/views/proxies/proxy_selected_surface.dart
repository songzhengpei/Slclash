import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

/// Keep a hint of the theme's selection tint without coloring the whole row
/// as strongly as the indicator. The pill samples this same opaque surface.
Color proxySelectedSurface(SurgeTheme surge) {
  final dark = surge.card.computeLuminance() < .18;
  final neutral = Color.alphaBlend(
    (dark ? Colors.white : Colors.black).withValues(alpha: dark ? .11 : .06),
    surge.card,
  );
  final defaultRow = Color.alphaBlend(
    surge.primary.withValues(alpha: surge.opacity.selectedSurface),
    surge.card,
  );
  final mutedFill = Color.lerp(neutral, surge.selectedFill, .46)!;
  return Color.lerp(defaultRow, mutedFill, dark ? .5 : .45)!;
}
