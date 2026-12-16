import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/ui_renewal.dart';

/// Shared background treatment for surfaces using the 04 material.
abstract final class SurgeGlass {
  static const bool enabled =
      uiRenewalEnabled && bool.fromEnvironment('SLCLASH_GLASS_04');

  static double tint(bool dark) => dark ? .52 : .44;
  static double controlTint(bool dark) => dark ? .45 : .46;
  static double navigationTint(bool dark) => dark ? .36 : .32;

  // Convert linear luminance back to sRGB before assigning all three channels.
  static ui.Color neutral(ui.Color color) {
    final y = color.computeLuminance();
    final gray = y <= .0031308
        ? 12.92 * y
        : 1.055 * math.pow(y, 1 / 2.4) - .055;
    return ui.Color.from(alpha: color.a, red: gray, green: gray, blue: gray);
  }

  static const double shieldOpacity = .75;
  static ui.ImageFilter get filter => _glass;

  // Broad sheet backgrounds must dissolve the silhouettes of controls below.
  static double sheetTint(bool dark) => dark ? .52 : .54;
  static ui.ImageFilter sheetFilter(bool dark) =>
      dark ? _darkSheet : _lightSheet;

  static const _boost = .12;
  static const _r = -.2126 * _boost;
  static const _g = -.7152 * _boost;
  static const _b = -.0722 * _boost;
  static final _glass = _filter(10);
  static final _lightSheet = _filter(24);
  static final _darkSheet = _filter(22);

  static ui.ImageFilter _filter(double sigma) => ui.ImageFilter.compose(
    inner: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    // Y + 1.12 * (RGB - Y), with the alpha channel unchanged.
    outer: const ui.ColorFilter.matrix([
      1 + _boost + _r, _g, _b, 0, 0, //
      _r, 1 + _boost + _g, _b, 0, 0, //
      _r, _g, 1 + _boost + _b, 0, 0, //
      0, 0, 0, 1, 0,
    ]),
  );
}
