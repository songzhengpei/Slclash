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

Widget _host(StaticThemeSpec spec, Widget child) => _themed(
  spec.colorScheme,
  SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
  child,
);

Widget _themed(ColorScheme scheme, SurgeTheme surge, Widget child) {
  final text = buildSlclashTextTheme();
  return MaterialApp(
    localizationsDelegates: const [AppLocalizations.delegate],
    themeAnimationDuration: Duration.zero,
    theme: ThemeData(
      colorScheme: scheme,
      textTheme: text,
      extensions: [SurgeTypography.fromTextTheme(text), surge],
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

  final dynamicSchemes = [
    for (final brightness in Brightness.values)
      ColorScheme.fromSeed(seedColor: Colors.purple, brightness: brightness),
  ];
  for (final (scheme, surge) in [
    for (final spec in StaticThemeSpec.values)
      (
        spec.colorScheme,
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ),
    for (final scheme in dynamicSchemes)
      (scheme, SurgeTheme.fromColorScheme(scheme)),
  ]) {
    final palette = surge.semantic.palette;
    final groupInks = {
      GroupType.Selector: palette.selector,
      GroupType.URLTest: palette.urlTest,
      GroupType.Fallback: palette.fallback,
      GroupType.LoadBalance: palette.loadBalance,
      GroupType.Relay: palette.relay,
    };
    final latency = {
      599: palette.latencyGood,
      600: palette.latencySlow,
      -1: palette.latencyFailed,
    };
    testWidgets(
      '${surge.family} ${surge.brightness} uses all five strategy roles and corrects latency on both surfaces',
      (tester) async {
        for (final selected in [false, true]) {
          final surface = selected ? proxySelectedSurface(surge) : surge.card;
          await tester.pumpWidget(
            _themed(
              scheme,
              surge,
              Column(
                children: [
                  for (final type in GroupType.values)
                    ProxyGroupTitle(
                      name: 'Sample',
                      type: type,
                      dense: true,
                      refined: true,
                    ),
                  for (final delay in latency.keys)
                    ProxyDelayPill(
                      delay: delay,
                      selected: selected,
                      selectedSurface: surface,
                      onTap: () {},
                    ),
                ],
              ),
            ),
          );
          await tester.pump();
          final colors = <Color>{};
          for (final type in GroupType.values) {
            final ink = tester.widget<Text>(find.text(type.name)).style!.color!;
            expect(ink, groupInks[type]);
            _checkInk(ink, surface);
            colors.add(ink);
          }
          expect(colors, hasLength(5));
          final badges = tester
              .widgetList<SurgeMetricBadge>(find.byType(SurgeMetricBadge))
              .toList();
          expect(badges, hasLength(3));
          for (final (i, accent) in latency.values.indexed) {
            final badge = badges[i];
            final bg = Color.alphaBlend(badge.background, surface);
            expect(badge.foreground, surge.readableInk(accent, bg, minimum: 5));
            _checkInk(badge.foreground, bg);
          }
        }
      },
    );

    testWidgets(
      '${surge.family} ${surge.brightness} right aligned readouts and separate targets',
      (tester) async {
        var taps = 0;
        var selections = 0;
        for (final selected in [false, true]) {
          final surface = selected ? proxySelectedSurface(surge) : surge.card;
          for (final delay in [null, 0, 39, 600, 1234, -1]) {
            await tester.pumpWidget(
              _themed(
                scheme,
                surge,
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
              final accent = delay < 600
                  ? palette.latencyGood
                  : palette.latencySlow;
              expect(
                digits.style!.color,
                surge.readableInk(accent, surface, minimum: 5),
              );
              _checkInk(digits.style!.color!, surface);
              _checkInk(unit.style!.color!, surface);
            } else {
              expect(readout.data, delay == null ? 'Test' : 'Timeout');
              if (delay != null) {
                expect(
                  readout.style!.color,
                  surge.readableInk(palette.latencyFailed, surface, minimum: 5),
                );
              }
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
