import 'dart:math' as math;

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/proxy_delay_pill.dart';
import 'package:fl_clash/views/proxies/proxy_polish.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

final _textTheme = buildSlclashTextTheme();

Widget _host(
  StaticThemeSpec spec,
  Widget child, {
  Locale locale = const Locale('zh', 'CN'),
}) => MaterialApp(
  locale: locale,
  supportedLocales: AppLocalizations.delegate.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  themeAnimationDuration: Duration.zero,
  theme: ThemeData(
    colorScheme: spec.colorScheme,
    textTheme: _textTheme,
    extensions: [
      SurgeTypography.fromTextTheme(_textTheme),
      SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
    ],
  ),
  home: Scaffold(body: child),
);

void main() {
  test('debug builds keep the original proxy controls', () {
    expect(proxyPolishEnabled, isFalse);
  });

  testWidgets('delay ink clears 4.5 on both actual row surfaces', (
    tester,
  ) async {
    for (final spec in StaticThemeSpec.values) {
      for (final selected in [false, true]) {
        await tester.pumpWidget(
          _host(
            spec,
            SurgeSelectableRow(
              selected: selected,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final value in [null, 0, -1, 599, 600, 9999])
                    ProxyDelayPill(
                      delay: value,
                      selected: selected,
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final row = tester.widget<Ink>(find.byType(Ink));
        final surface = (row.decoration! as BoxDecoration).color!;
        final badges = tester.widgetList<SurgeMetricBadge>(
          find.byType(SurgeMetricBadge),
        );
        expect(badges, hasLength(6));
        for (final badge in badges) {
          final bg = Color(
            Color.alphaBlend(badge.background, surface).toARGB32(),
          );
          final fg = Color(Color.alphaBlend(badge.foreground, bg).toARGB32());
          final a = bg.computeLuminance() + .05;
          final b = fg.computeLuminance() + .05;
          expect(
            math.max(a / b, b / a),
            greaterThanOrEqualTo(4.5),
            reason:
                '${spec.preset} ${spec.brightness} selected=$selected ${badge.label}',
          );
        }
      }
    }
  });

  for (final reduced in [true, false]) {
    testWidgets('single readout on rapid retest, reduced motion $reduced', (
      tester,
    ) async {
      var tests = 0;
      var selections = 0;
      final delay = ValueNotifier<int?>(null);
      addTearDown(delay.dispose);
      await tester.pumpWidget(
        _host(
          StaticThemeSpec.blueWhiteLight,
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: SizedBox(
              width: 280,
              child: SurgeSelectableRow(
                selected: true,
                onTap: () => selections++,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'long node name ' * 8,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ValueListenableBuilder(
                      valueListenable: delay,
                      builder: (_, value, _) => ProxyDelayPill(
                        delay: value,
                        selected: true,
                        onTap: () => tests++,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pill = find.byType(ProxyDelayPill);
      final bounds = tester.getRect(pill);
      expect(find.text('测速'), findsOneWidget);
      await tester.tap(pill);
      expect((tests, selections), (1, 0));
      for (final value in [0, 599, 0, -1, 0, 9999]) {
        delay.value = value;
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getRect(pill), bounds);
          expect(
            find.byType(CircularProgressIndicator),
            findsNWidgets(value == 0 ? 1 : 0),
          );
          final text = find.descendant(of: pill, matching: find.byType(Text));
          expect(text, findsNWidgets(value == 0 ? 0 : 1));
          if (value != 0) {
            expect(
              tester.widget<Text>(text).data,
              value < 0 ? '超时' : '$value ms',
            );
            expect(
              tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
              isFalse,
            );
          }
        }
      }
      await tester.tapAt(const Offset(40, 10));
      expect((tests, selections), (1, 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('English action and timeout remain compact', (tester) async {
    await tester.pumpWidget(
      _host(
        StaticThemeSpec.blueWhiteLight,
        Column(
          children: [
            for (final value in [null, -1])
              ProxyDelayPill(delay: value, selected: false, onTap: () {}),
          ],
        ),
        locale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test'), findsOneWidget);
    expect(find.text('Timeout'), findsOneWidget);
  });
}
