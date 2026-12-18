import 'package:fl_clash/common/utils.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/views/dashboard/node_delay_badge.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/widgets/surge/surge_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const key = Key('node');
  Future<BuildContext> mount(
    WidgetTester tester,
    ColorScheme scheme,
    SheetFinish finish,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: SheetSurface(
          finish: finish,
          color: scheme.surface,
          header: const SizedBox(height: 32),
          body: const SizedBox(key: key, height: 36),
        ),
      ),
    );
    return tester.element(find.byKey(key));
  }

  testWidgets('other sheet finishes preserve transparent tint and ink', (
    tester,
  ) async {
    for (final finish in SheetFinish.values) {
      if (finish == SheetFinish.layered) continue;
      final context = await mount(
        tester,
        StaticThemeSpec.grayBlackLight.colorScheme,
        finish,
      );
      final badge = nodeDelayBadgeColors(
        context,
        accent: Colors.green,
        selected: true,
      );
      expect(badge.foreground, Colors.green);
      expect(badge.background, Colors.green.withValues(alpha: .1));
    }
  });

  void check(String name, ColorScheme scheme, SurgeColors colors) {
    testWidgets('layered delay badge on ${scheme.brightness} $name', (
      tester,
    ) async {
      final context = await mount(tester, scheme, SheetFinish.layered);
      for (final selected in [false, true]) {
        for (final accent in [
          colors.textSecondary,
          utils.getDelayColor(48)!,
          utils.getDelayColor(599)!,
          utils.getDelayColor(600)!,
          colors.red,
        ]) {
          final badge = nodeDelayBadgeColors(
            context,
            accent: accent,
            selected: selected,
          );
          final ink = Color(badge.foreground.toARGB32());
          final base = Color(badge.background.toARGB32());
          expect(base.a, 1);
          expect(ink.a, 1);
          final a = ink.computeLuminance() + .05;
          final b = base.computeLuminance() + .05;
          expect(
            scheme.brightness == Brightness.dark ? a / b : b / a,
            greaterThanOrEqualTo(4.9),
            reason: 'selected=$selected, accent=$accent, ink=$ink, base=$base',
          );
          if (accent != colors.textSecondary) {
            // HSLColor reads 8-bit channels, so allow a degree of rounding.
            expect(
              HSLColor.fromColor(badge.foreground).hue,
              closeTo(HSLColor.fromColor(accent).hue, 1),
            );
          }
        }
      }
    });
  }

  for (final theme in StaticThemeSpec.values) {
    check(theme.preset.name, theme.colorScheme, theme.colors);
  }
  for (final brightness in Brightness.values) {
    for (final variant in [
      DynamicSchemeVariant.monochrome,
      DynamicSchemeVariant.tonalSpot,
      DynamicSchemeVariant.content,
    ]) {
      final scheme = ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: brightness,
        dynamicSchemeVariant: variant,
      );
      check(variant.name, scheme, SurgeColors.fromColorScheme(scheme));
    }
  }
}
