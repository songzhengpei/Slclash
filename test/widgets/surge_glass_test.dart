import 'dart:ui';

import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('navigation, controls and large surfaces have independent tints', () {
    for (final dark in [false, true]) {
      expect(SurgeGlass.navigationTint(dark), dark ? .36 : .32);
      expect(SurgeGlass.controlTint(dark), dark ? .45 : .46);
      expect(SurgeGlass.tint(dark), dark ? .52 : .44);
      expect(SurgeGlass.sheetTint(dark), dark ? .52 : .54);
    }
  });

  test('neutral preserves sRGB luminance and alpha, including near black', () {
    for (final color in const [
      Color(0x00000000),
      Color(0x40030901),
      Color(0xAA0065CC),
      Color(0xFF74665A),
      Color(0xFFFFFFFF),
    ]) {
      final neutral = SurgeGlass.neutral(color);
      expect(neutral.a, color.a);
      expect(neutral.r, neutral.g);
      expect(neutral.g, neutral.b);
      expect(
        neutral.computeLuminance(),
        closeTo(color.computeLuminance(), 1e-9),
      );
    }
  });
}
