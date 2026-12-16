import 'dart:math' as math;

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/views/proxies/proxy_polish.dart';
import 'package:fl_clash/views/proxies/proxy_selected_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color first, Color second) {
  final a = Color(first.toARGB32()).computeLuminance() + .05;
  final b = Color(second.toARGB32()).computeLuminance() + .05;
  return math.max(a / b, b / a);
}

void main() {
  final textTheme = buildSlclashTextTheme();
  final typography = SurgeTypography.fromTextTheme(textTheme);

  test('compact selection changes weight alone and remains profile-only', () {
    expect(proxyHierarchyEnabled, isFalse);
    final normal = typography.compactRowTitle;
    final selected = typography.selectedCompactRowTitle;
    expect(selected.fontWeight!.value, greaterThan(normal.fontWeight!.value));
    expect(
      selected,
      normal.copyWith(fontWeight: typography.selectedRowTitle.fontWeight),
    );
  });

  for (final spec in StaticThemeSpec.values) {
    testWidgets(
      '${spec.preset.name} ${spec.brightness.name} separates selection and preserves delay contrast',
      (tester) async {
        final surge = SurgeTheme.fromColors(
          spec.colors,
          stateColors: spec.stateColors,
        );
        final surface = proxySelectedSurface(surge);
        expect(surface.a, 1);
        final light = spec.brightness == Brightness.light;
        expect(
          _contrast(surface, surge.card),
          light ? inInclusiveRange(1.08, 1.14) : inInclusiveRange(1.17, 1.29),
        );
        expect(
          _contrast(surge.textPrimary, surface),
          greaterThanOrEqualTo(4.5),
        );
        if (spec.preset == StaticThemePreset.grayBlack) {
          final gray = light ? 242 : 48;
          expect(surface.r * 255, closeTo(gray, 1));
          expect(surface.g * 255, closeTo(gray, 1));
          expect(surface.b * 255, closeTo(gray - 1, 1));
        }

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [AppLocalizations.delegate],
            theme: ThemeData(
              colorScheme: spec.colorScheme,
              textTheme: textTheme,
              extensions: [surge, typography],
            ),
            home: Scaffold(
              body: SurgeSelectableRow(
                selected: true,
                selectedSurfaceColor: surface,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final value in [null, 0, -1, 599, 600, 9999])
                      ProxyDelayPill(
                        delay: value,
                        selected: true,
                        selectedSurface: surface,
                        onTap: () {},
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final ink = tester.widget<Ink>(find.byType(Ink));
        final painted = (ink.decoration! as BoxDecoration).color!;
        expect(painted, surface);
        final badges = tester.widgetList<SurgeMetricBadge>(
          find.byType(SurgeMetricBadge),
        );
        expect(badges, hasLength(6));
        for (final badge in badges) {
          final base = Color.alphaBlend(badge.background, painted);
          expect(
            _contrast(Color.alphaBlend(badge.foreground, base), base),
            greaterThanOrEqualTo(4.5),
            reason: badge.label,
          );
        }
      },
    );
  }
}
