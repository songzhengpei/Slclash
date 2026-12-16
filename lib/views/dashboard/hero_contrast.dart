import 'dart:math' as math;

import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const heroContrast = HeroContrast(
  profile: uiRenewalEnabled,
  variant: String.fromEnvironment('SL_HERO_CONTRAST'),
);

class HeroContrast {
  const HeroContrast({required bool profile, required String variant})
    : ink = profile && variant == 'ink';

  final bool ink;

  ({Color background, Color border}) pill({
    required bool onBlue,
    required bool dynamicColor,
  }) {
    if (ink) {
      // The paused surface (#DC851B) needs 24% black for 4.65:1.
      return (
        background: Colors.black.withValues(alpha: 0.24),
        border: Colors.white.withValues(alpha: 0.12),
      );
    }
    return (
      background: Colors.white.withValues(
        alpha: onBlue && dynamicColor ? 0.24 : 0.18,
      ),
      border: Colors.white.withValues(
        alpha: onBlue ? (dynamicColor ? 0.28 : 0.16) : 0.18,
      ),
    );
  }

  Color _actionStart(Color base) {
    if (!ink) return base;
    // Approximate sRGB gamma with a little headroom for 8-bit rounding.
    const target = 1.05 / 4.85 - 0.05;
    final luminance = base.computeLuminance();
    if (luminance <= target) return base;
    final scale = math.pow(target / luminance, 1 / 2.2).toDouble();
    return Color.lerp(Colors.black, base, scale)!;
  }

  LinearGradient action(Color base) {
    final start = _actionStart(base);
    return LinearGradient(
      colors: [start, Color.lerp(start, Colors.black, 0.16)!],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }

  LinearGradient get sheen {
    final color = ink ? Colors.black : Colors.white;
    return LinearGradient(
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: ink ? 0.10 : 0.18),
        color.withValues(alpha: 0),
      ],
    );
  }
}
