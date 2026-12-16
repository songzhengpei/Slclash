import 'dart:math' as math;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/views/proxies/proxy_header_detail.dart';
import 'package:fl_clash/views/proxies/proxy_polish.dart';
import 'package:fl_clash/views/proxies/proxy_selected_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(StaticThemeSpec spec, Widget child) {
  final text = buildSlclashTextTheme();
  return MaterialApp(
    localizationsDelegates: const [AppLocalizations.delegate],
    themeAnimationDuration: Duration.zero,
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [
        SurgeTypography.fromTextTheme(text),
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ],
    ),
    home: MediaQuery(
      data: const MediaQueryData(size: Size(384, 800)),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void _checkInk(Color ink, Color bg) {
  final a =
      Color(Color.alphaBlend(ink, bg).toARGB32()).computeLuminance() + .05;
  final b = Color(bg.toARGB32()).computeLuminance() + .05;
  expect(math.max(a / b, b / a), greaterThanOrEqualTo(4.5));
}

void main() {
  testWidgets('single column and debug keep the original badge', (
    tester,
  ) async {
    expect(proxyRefinementEnabled, isFalse);
    await tester.pumpWidget(
      _host(
        StaticThemeSpec.grayBlackLight,
        Column(
          children: [
            ProxyDelayPill(
              delay: 45,
              selected: false,
              onTap: () {},
              compact: true,
            ),
            ProxyDelayPill(
              delay: 45,
              selected: false,
              onTap: () {},
              refined: true,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SurgeMetricBadge), findsNWidgets(2));
  });

  for (final spec in StaticThemeSpec.values) {
    final surge = SurgeTheme.fromColors(
      spec.colors,
      stateColors: spec.stateColors,
    );
    testWidgets(
      '${spec.preset} ${spec.brightness} preserves Fallback and recolors four labels',
      (tester) async {
        await tester.pumpWidget(
          _host(
            spec,
            Column(
              children: [
                for (final type in GroupType.values)
                  for (final refined in [false, true])
                    ProxyGroupTitle(
                      name: 'Sample',
                      type: type,
                      dense: true,
                      refined: refined,
                    ),
              ],
            ),
          ),
        );
        await tester.pump();
        final colors = <Color>{};
        final dark = spec.brightness == Brightness.dark;
        for (final type in GroupType.values) {
          final finder = find.text(type.name);
          final before = tester.widget<Text>(finder.first).style!;
          final after = tester.widget<Text>(finder.last).style!;
          expect(after, before.copyWith(color: after.color));
          expect(after.color, switch (type) {
            GroupType.Selector =>
              dark ? const Color(0xFF48DCC3) : const Color(0xFF00776B),
            GroupType.URLTest =>
              dark ? const Color(0xFFFF84B8) : const Color(0xFFB63270),
            GroupType.Fallback => before.color,
            GroupType.LoadBalance =>
              dark ? const Color(0xFFCA99FF) : const Color(0xFF883BC1),
            GroupType.Relay =>
              dark ? const Color(0xFF96A8FF) : const Color(0xFF4055CC),
          });
          _checkInk(after.color!, surge.card);
          colors.add(after.color!);
        }
        expect(colors, hasLength(5));
      },
    );

    testWidgets(
      '${spec.preset} ${spec.brightness} right aligned readouts and separate targets',
      (tester) async {
        var taps = 0;
        var selections = 0;
        for (final selected in [false, true]) {
          final surface = selected ? proxySelectedSurface(surge) : surge.card;
          for (final delay in [null, 0, 39, 600, 1234, -1]) {
            await tester.pumpWidget(
              _host(
                spec,
                SizedBox(
                  width: 176,
                  height: 61,
                  child: SurgeSelectableRow(
                    selected: selected,
                    selectedSurfaceColor: surface,
                    onTap: () => selections++,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ProxyDelayPill(
                          delay: delay,
                          selected: selected,
                          selectedSurface: surface,
                          compact: true,
                          refined: true,
                          onTap: () => taps++,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            final pill = find.byType(ProxyDelayPill);
            final box = tester.getRect(pill);
            expect(box.width, greaterThanOrEqualTo(40));
            expect(box.height, 30);
            expect(find.byType(SurgeMetricBadge), findsNothing);
            final text = find.descendant(of: pill, matching: find.byType(Text));
            if (delay == 0) {
              expect(text, findsNothing);
              expect(find.byType(CircularProgressIndicator), findsOneWidget);
              continue;
            }
            expect(find.byType(CircularProgressIndicator), findsNothing);
            expect(tester.getTopRight(text).dx, closeTo(box.right, .01));
            final readout = tester.widget<Text>(text);
            if (delay != null && delay > 0) {
              final digits = readout.textSpan! as TextSpan;
              final unit = digits.children!.single as TextSpan;
              expect(digits.toPlainText(), '$delay ms');
              expect(
                digits.style!.fontFeatures,
                contains(const FontFeature.tabularFigures()),
              );
              expect(
                digits.style!.fontSize,
                greaterThan(unit.style!.fontSize!),
              );
              _checkInk(digits.style!.color!, surface);
              _checkInk(unit.style!.color!, surface);
            } else {
              expect(readout.data, delay == null ? 'Test' : 'Timeout');
              _checkInk(readout.style!.color!, surface);
            }
            await tester.tapAt(Offset(box.left + 2, box.center.dy));
            expect(tester.takeException(), isNull);
          }
        }
        expect(taps, 10);
        expect(selections, 0);
      },
    );
  }
}
