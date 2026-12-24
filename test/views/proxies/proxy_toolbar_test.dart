import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/proxy_toolbar.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({required Widget toolbar, bool zh = true}) {
  const spec = StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();
  return MaterialApp(
    locale: zh ? const Locale('zh', 'CN') : const Locale('en'),
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    theme: ThemeData(
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
        SurgeTypography.fromTextTheme(text),
      ],
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('代理'), actions: [toolbar]),
    ),
  );
}

void main() {
  testWidgets('settings sliders open settings only on tap', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(toolbar: ProxyToolbar(onSettings: () => calls++)),
    );
    await tester.pumpAndSettle();
    final glyph = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ManagementSliders,
    );
    expect(tester.getSize(glyph), const Size.square(20));
    expect(tester.renderObject(glyph), paintsExactlyCountTimes(#drawLine, 3));
    expect(tester.renderObject(glyph), paintsExactlyCountTimes(#drawCircle, 3));
    final tracks = paints;
    for (final knob in const [
      Offset(6.5, 4.5),
      Offset(13.5, 10),
      Offset(6.5, 15.5),
    ]) {
      tracks
        ..line(p1: Offset(2, knob.dy), p2: Offset(18, knob.dy))
        ..circle(
          x: knob.dx,
          y: knob.dy,
          radius: 2.05,
          style: PaintingStyle.fill,
        );
    }
    expect(tester.renderObject(glyph), tracks);
    expect(find.byIcon(SurgeIcons.moreVertical), findsNothing);
    final settings = find.byTooltip('设置');
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(calls, 1);
    await tester.longPress(settings);
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(calls, 1);
    await tester.tapAt(const Offset(10, 500));
    await tester.pumpAndSettle();
  });
  for (final top in [0.0, 24.0, 45.0]) {
    testWidgets('anchor with $top dp status inset', (tester) async {
      await tester.binding.setSurfaceSize(const Size(384, 800));
      final status = FakeViewPadding(top: top * tester.view.devicePixelRatio);
      tester.view.padding = status;
      tester.view.viewPadding = status;
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final zh in [true, false]) {
        for (final hasProviders in [false, true]) {
          var settings = 0;
          var providers = 0;
          await tester.pumpWidget(
            _host(
              zh: zh,
              toolbar: ProxyToolbar(
                onSettings: () => settings++,
                onProviders: hasProviders ? () => providers++ : null,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final manage = find.byTooltip(zh ? '设置' : 'Settings');
          final resources = find.byTooltip(zh ? '提供者' : 'Providers');
          expect(tester.getSize(manage), const Size.square(48));
          expect(tester.getTopLeft(manage).dy, greaterThanOrEqualTo(top));
          expect(
            find.descendant(
              of: find.byType(ProxyToolbar),
              matching: find.byType(BackdropFilter),
            ),
            findsNothing,
          );
          expect(resources, hasProviders ? findsOneWidget : findsNothing);
          if (hasProviders) {
            expect(tester.getSize(resources), const Size.square(48));
            expect(tester.getTopRight(resources), tester.getTopLeft(manage));
            await tester.tap(resources);
            await tester.pumpAndSettle();
            expect(settings, 0);
            expect(providers, 1);
          }
          await tester.tap(manage);
          await tester.pumpAndSettle();
          expect(settings, 1);
          expect(providers, hasProviders ? 1 : 0);
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
}
