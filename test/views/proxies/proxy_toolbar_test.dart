import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/proxies/header_lab.dart';
import 'package:fl_clash/views/proxies/proxy_toolbar.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  Widget? toolbar,
  int columns = 1,
  VoidCallback? onSwitch,
  HeaderLab? lab,
  bool zh = true,
  bool providers = true,
}) {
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
      appBar: AppBar(
        title: const Text('代理'),
        actions: [
          toolbar ??
              ProxyToolbar(
                columns: columns,
                onSwitch: onSwitch,
                wrapMore: lab == null
                    ? null
                    : (child) => lab.target(child: child, counts: () => []),
                overflow: SlAppBarOverflowAction(
                  tooltip: '更多',
                  popup: CommonPopupMenu(
                    items: [
                      if (providers)
                        PopupMenuItemData(
                          icon: SurgeIcons.providerDownload,
                          label: '提供者',
                          onPressed: () {},
                        ),
                      PopupMenuItemData(
                        icon: SurgeIcons.tune,
                        label: '设置',
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('direct settings sliders retain M02 and legacy menus keep dots', (
    tester,
  ) async {
    final lab = HeaderLab();
    addTearDown(lab.dispose);
    var calls = 0;
    await tester.pumpWidget(
      _host(
        toolbar: ProxyToolbar.sheets(
          showSliders: true,
          onSettings: () => calls++,
          wrapMore: (child) => lab.target(child: child, counts: () => []),
        ),
      ),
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
    expect(find.text('04 轻透磨砂'), findsOneWidget);
    expect(calls, 1);
    await tester.tapAt(const Offset(10, 500));
    await tester.pumpAndSettle();
    for (final toolbar in [ProxyToolbar.sheets(onSettings: () {}), null]) {
      await tester.pumpWidget(_host(toolbar: toolbar));
      await tester.pumpAndSettle();
      expect(glyph, findsNothing);
      expect(find.byIcon(SurgeIcons.moreVertical), findsOneWidget);
    }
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
      await tester.pumpWidget(_host(columns: 1, onSwitch: () {}));
      await tester.pumpAndSettle();
      final more = find.byTooltip('更多');
      final anchor = tester.getRect(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      final menu = tester.getRect(find.byType(CommonPopupMenu));
      expect(menu.right, 368);
      expect(menu.top - (anchor.center.dy + 19), 4);
      expect(menu.bottom, lessThan(800));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'separate 48 dp toolbar targets, action tooltip and anchored menu',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(384, 800));
      final status = FakeViewPadding(top: 45 * tester.view.devicePixelRatio);
      tester.view.padding = status;
      tester.view.viewPadding = status;
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var taps = 0;
      final lab = HeaderLab();
      addTearDown(lab.dispose);
      await tester.pumpWidget(
        _host(columns: 1, onSwitch: () => taps++, lab: lab),
      );
      await tester.pumpAndSettle();
      final change = find.byTooltip('切换到双列');
      final more = find.byTooltip('更多');
      expect(tester.getSize(change), const Size.square(48));
      final glyph = find.descendant(
        of: find.byType(ProxyToolbar),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.size == const Size(18, 16),
        ),
      );
      final glyphRect = tester.getRect(glyph);
      expect(glyphRect.center, tester.getCenter(change));
      expect(tester.renderObject(glyph), paintsExactlyCountTimes(#drawLine, 6));
      expect(
        tester.renderObject(glyph),
        paintsExactlyCountTimes(#drawCircle, 0),
      );
      expect(tester.getSize(more), const Size.square(48));
      expect(tester.getTopRight(change), tester.getTopLeft(more));
      expect(find.bySemanticsLabel('切换到双列'), findsOneWidget);
      expect(find.bySemanticsLabel('更多'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ProxyToolbar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      await tester.tapAt(tester.getTopRight(change) + const Offset(-1, 1));
      await tester.pumpAndSettle();
      expect(taps, 1);
      await tester.pumpWidget(
        _host(columns: 2, onSwitch: () => taps++, lab: lab),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('切换到单列'), findsOneWidget);
      expect(tester.getRect(glyph), glyphRect);
      expect(
        tester.renderObject(glyph),
        paintsExactlyCountTimes(#drawCircle, 3),
      );
      expect(tester.renderObject(glyph), paintsExactlyCountTimes(#drawLine, 3));
      await tester.longPress(find.byTooltip('切换到单列'));
      await tester.pumpAndSettle();
      expect(find.text('切换到单列'), findsOneWidget);
      expect(taps, 1);
      final anchor = tester.getRect(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.text('提供者'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      final menu = tester.getRect(find.byType(CommonPopupMenu));
      expect(menu.right, lessThanOrEqualTo(384 - 16));
      expect(menu.right, greaterThan(anchor.center.dx));
      expect(menu.top, greaterThan(anchor.center.dy));
      await tester.tapAt(const Offset(20, 500));
      await tester.pumpAndSettle();
      await tester.longPress(more);
      await tester.pumpAndSettle();
      expect(find.text('04 轻透磨砂'), findsOneWidget);
      expect(find.text('设置'), findsNothing);
      expect(taps, 1);
      await tester.tapAt(const Offset(20, 500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow fallback only shows more; English shows the target column count',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_host(columns: 1, zh: false, providers: false));
      await tester.pumpAndSettle();
      expect(find.byType(SurgePressable), findsOneWidget);
      expect(tester.getSize(find.byTooltip('更多')), const Size.square(48));
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('提供者'), findsNothing);
      expect(find.text('设置'), findsOneWidget);
      await tester.tapAt(const Offset(20, 500));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_host(columns: 1, zh: false, onSwitch: () {}));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Columns · 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
