import 'package:fl_clash/common/color.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;

void _contrast(Color ink, Color base, double floor) {
  double luminance(Color c) => Color(c.toARGB32()).computeLuminance() + .05;
  final a = luminance(ink), b = luminance(base);
  expect(
    a > b ? a / b : b / a,
    greaterThanOrEqualTo(floor),
    reason: '$ink on $base',
  );
}

void _verify(SurgeTheme theme) {
  final p = theme.semantic.palette;
  final strategies = [
    p.selector,
    p.urlTest,
    p.fallback,
    p.loadBalance,
    p.relay,
  ];
  expect(strategies.toSet(), hasLength(5));
  final hct = strategies.map((c) => Hct.fromInt(c.toARGB32()));
  final tones = hct.map((c) => c.tone).toList()..sort();
  final chromas = hct.map((c) => c.chroma).toList()..sort();
  expect(tones.last - tones.first, lessThan(2));
  expect(chromas.last - chromas.first, lessThan(6));
  _contrast(p.onAction, p.start, 4.5);
  _contrast(p.onAction, p.stop, 4.5);
  for (final surface in [
    theme.background,
    theme.card,
    theme.elevatedCard,
    theme.selectedFill,
    Color.alphaBlend(theme.navBar, theme.background),
  ]) {
    _contrast(theme.selectionInk(surface), surface, 5.5);
    _contrast(theme.readableInk(theme.textSecondary, surface), surface, 4.5);
    for (final ink in [
      p.connected,
      p.idle,
      p.paused,
      p.url,
      p.file,
      p.check,
      p.latencyGood,
      p.latencySlow,
      p.latencyFailed,
      ...strategies,
    ]) {
      _contrast(ink, surface, 4.5);
    }
  }
}

void main() {
  for (final spec in StaticThemeSpec.values) {
    test(
      '${spec.preset.name} ${spec.brightness.name} preserves its explicit family',
      () {
        final theme = SurgeTheme.fromColors(
          spec.colors,
          stateColors: spec.stateColors,
        );
        expect(theme.brightness, spec.brightness);
        expect(theme.family.name, spec.preset.name);
        expect(theme.semantic.palette.check, theme.semantic.palette.url);
        _verify(theme);
        if (spec.brightness == Brightness.dark) {
          // A synthetic black backdrop also covers future static OLED surfaces.
          _verify(
            SurgeTheme.fromColors(
              spec.colors.copyWith(background: Colors.black),
              stateColors: spec.stateColors,
            ),
          );
        }
      },
    );
  }

  for (final brightness in Brightness.values) {
    for (final black in [false, if (brightness == Brightness.dark) true]) {
      test(
        'dynamic ${brightness.name}, pure black $black keeps functional hues',
        () {
          for (final seed in [
            Colors.pink,
            Colors.lime,
            Colors.blue,
            Colors.grey,
          ]) {
            final scheme = ColorScheme.fromSeed(
              seedColor: seed,
              brightness: brightness,
            ).toPureBlack(black);
            final theme = SurgeTheme.fromColorScheme(scheme);
            expect(theme.family, SurgeColorFamily.dynamicColor);
            expect(theme.brightness, brightness);
            if (black) expect(theme.background, Colors.black);
            _verify(theme);
            final p = theme.semantic.palette;
            final green = Hct.fromInt(p.latencyGood.toARGB32()).hue;
            final amber = Hct.fromInt(p.latencySlow.toARGB32()).hue;
            final red = Hct.fromInt(p.latencyFailed.toARGB32()).hue;
            expect(green, inInclusiveRange(125, 180));
            expect(amber, inInclusiveRange(40, 105));
            expect(red < 40 || red > 345, isTrue);
          }
        },
      );
    }
  }

  test('the preset does not depend on a matching dynamic primary', () {
    const spec = StaticThemeSpec.grayBlackLight;
    final dynamic = SurgeTheme.fromColorScheme(spec.colorScheme);
    final fixed = SurgeTheme.fromColors(
      spec.colors,
      stateColors: spec.stateColors,
    );
    expect(dynamic.primary, fixed.primary);
    expect(dynamic.family, SurgeColorFamily.dynamicColor);
    expect(fixed.family, SurgeColorFamily.grayBlack);
    final mixed = fixed.lerp(dynamic, .25);
    expect(mixed.family, fixed.family);
    expect(
      mixed.semantic.palette.connected,
      Color.lerp(
        fixed.semantic.palette.connected,
        dynamic.semantic.palette.connected,
        .25,
      ),
    );
    expect(fixed.lerp(dynamic, 1).family, dynamic.family);
    expect(fixed.copyWith(primary: Colors.cyan).family, fixed.family);
  });

  test('numeric roles preserve existing measurements with quieter units', () {
    const value = SlclashTypeScale.numericValue;
    const unit = SlclashTypeScale.numericUnit;
    expect(value.fontFeatures, const [FontFeature.tabularFigures()]);
    expect(value.fontSize, 15);
    expect(unit.fontSize, 12);
    expect(unit.fontWeight!.value, lessThan(value.fontWeight!.value));
    expect(SlclashTypeScale.overviewTraffic, value);
    expect(SlclashTypeScale.overviewTrafficUnit, unit);
  });

  test('interaction timings stay within the shared rhythm', () {
    expect(SurgeDurations.press.inMilliseconds, inInclusiveRange(70, 100));
    expect(SurgeDurations.release.inMilliseconds, inInclusiveRange(120, 160));
    expect(SurgeDurations.selection.inMilliseconds, inInclusiveRange(140, 180));
    expect(SurgeDurations.slide.inMilliseconds, inInclusiveRange(180, 240));
    expect(SurgeDurations.page.inMilliseconds, 300);
    expect(SurgeDurations.pageMax.inMilliseconds, 340);
    expect(SurgeDurations.glass.inMilliseconds, inInclusiveRange(450, 550));
  });
}
