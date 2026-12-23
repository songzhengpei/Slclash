import 'dart:ui' show ImageByteFormat, Tristate;

import 'package:fl_clash/common/color.dart';
import 'package:fl_clash/models/config.dart' show dynamicColorSchemeVariants;
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:fl_clash/widgets/surge/surge_selection_lens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final ratio = (a.computeLuminance() + 0.05) / (b.computeLuminance() + 0.05);
  return ratio < 1 ? 1 / ratio : ratio;
}

Finder _mark(double radius) => find.byWidgetPredicate((widget) {
  if (widget is! DecoratedBox) return false;
  final decoration = widget.decoration;
  return decoration is BoxDecoration &&
      decoration.color != null &&
      decoration.borderRadius == BorderRadius.circular(radius);
});

void main() {
  final themes = [
    for (final spec in StaticThemeSpec.values)
      (
        spec.preset.name,
        spec.brightness,
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ),
    for (final variant in dynamicColorSchemeVariants)
      for (final brightness in Brightness.values)
        for (final pureBlack in [
          false,
          if (brightness == Brightness.dark) true,
        ])
          (
            'dynamic ${variant.name}${pureBlack ? ' pure black' : ''}',
            brightness,
            SurgeTheme.fromColorScheme(
              ColorScheme.fromSeed(
                seedColor: Colors.teal,
                dynamicSchemeVariant: variant,
                brightness: brightness,
              ).toPureBlack(pureBlack),
            ),
          ),
  ];
  for (final (name, brightness, surge) in themes) {
    testWidgets('base $name $brightness keeps selection and contrast together', (
      tester,
    ) async {
      final taps = <int>[];
      var holds = 0;
      final textTheme = buildSlclashTextTheme();
      final progress = ValueNotifier<double?>(null);
      addTearDown(progress.dispose);
      final surface = Color.alphaBlend(surge.navBar, surge.background);
      Widget host(int index, {bool glass04 = false}) {
        final nav = SurgeBottomNav(
          currentIndex: index,
          pageProgress: progress,
          items: [
            for (final label in ['首页', '代理', '订阅', '配置'])
              SurgeBottomNavItem(
                icon: Icons.home,
                iconOutlined: Icons.home_outlined,
                label: label,
              ),
          ],
          onTap: taps.add,
        );
        return MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            textTheme: textTheme,
            extensions: [surge, SurgeTypography.fromTextTheme(textTheme)],
          ),
          home: Align(
            alignment: Alignment.bottomLeft,
            child: SizedBox(
              width: 384,
              child: MediaQuery(
                data: const MediaQueryData(size: Size(384, 600)),
                child: NavShapeScope(
                  shape: NavShape.base,
                  child: GestureDetector(
                    onLongPress: () => holds++,
                    child: Builder(
                      builder: (context) => nav.buildForFinish(
                        context,
                        NavFinish.glass,
                        glass04: glass04,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      final mark = _mark(22);
      final tabs = find.byType(InkWell);
      Color markColor() =>
          (tester.widget<DecoratedBox>(mark).decoration as BoxDecoration)
              .color!;
      void verifySelection(int index, {bool lens = false}) {
        final fill = markColor();
        final icon = tester.widget<Icon>(find.byIcon(Icons.home));
        final label = tester.widget<Text>(
          find.descendant(of: tabs.at(index), matching: find.byType(Text)),
        );
        final dark = brightness == Brightness.dark;
        final glass = Color.alphaBlend(fill, surface);
        expect(fill.a, lens ? .91 : .06);
        expect(ThemeData.estimateBrightnessForColor(glass), brightness);
        expect(
          _contrast(glass, surface),
          lens
              ? greaterThan(1.10)
              : inInclusiveRange(1.005, dark ? 1.23 : 1.13),
        );
        for (final ink in [icon.color!, label.style!.color!]) {
          final visible = Color.alphaBlend(ink, glass);
          expect(_contrast(visible, glass), greaterThanOrEqualTo(5.5));
          expect(visible.computeLuminance(), inExclusiveRange(0, 1));
          expect(visible.computeLuminance() > glass.computeLuminance(), dark);
        }
        expect(
          tester.getCenter(mark).dx,
          closeTo(tester.getCenter(tabs.at(index)).dx, 1e-6),
        );
        expect(
          tester
              .getRect(mark)
              .contains(tester.getCenter(find.byIcon(Icons.home))),
          isTrue,
        );
        expect(
          tester
              .getSemantics(tabs.at(index))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
      }

      await tester.pumpWidget(host(0, glass04: true));
      await tester.pumpAndSettle();
      verifySelection(0, lens: true);
      final lens = find.byType(SurgeSelectionLens);
      expect(lens, findsOneWidget);
      final glass = tester.widget<SurgeSelectionLens>(lens);
      expect(glass.lightModeThumb, isFalse);
      expect(glass.radius, 22);
      final dark = brightness == Brightness.dark;
      expect(glass.film.a, dark ? .115 : .105);
      final limit = glass.navigationLimit;
      expect(limit, dark ? 74 : 200);
      final ink = tester.widget<Icon>(find.byIcon(Icons.home)).color!;
      expect(
        _contrast(ink, Color.fromARGB(255, limit, limit, limit)),
        greaterThanOrEqualTo(5.5),
      );
      final fallbackWorst = Color.alphaBlend(
        markColor(),
        dark ? Colors.white : Colors.black,
      );
      expect(_contrast(ink, fallbackWorst), greaterThanOrEqualTo(5.5));
      for (final base in [surface, surge.background, surge.card]) {
        final plane = Color.alphaBlend(glass.film, base);
        expect((plane.r - base.r).abs(), greaterThan(.075));
        expect(_contrast(ink, plane), greaterThanOrEqualTo(5.5));
      }
      expect(
        find.descendant(of: lens, matching: find.bySubtype<Icon>()),
        findsNothing,
      );
      expect(
        find.descendant(of: lens, matching: find.byType(Text)),
        findsNothing,
      );
      final initial = tester.getRect(lens);
      progress.value = .5;
      await tester.pump();
      expect(tester.getRect(lens), initial.shift(const Offset(44, 0)));
      expect(tester.getRect(mark), tester.getRect(lens));
      progress.value = null;
      await tester.pump();
      await tester.pumpWidget(host(0));
      await tester.pumpAndSettle();
      expect(lens, findsNothing);
      verifySelection(0);
      expect(markColor().a, .06);
      expect(find.byIcon(Icons.home_outlined), findsNWidgets(3));
      expect(tester.getSize(mark), const Size(80, 50));
      final center = tester.getCenter(tabs.first);
      expect(tester.getCenter(mark), center);
      expect(
        tester.getCenter(find.byIcon(Icons.home)),
        center - const Offset(0, 7.5),
      );
      expect(tester.getCenter(find.text('首页')), center + const Offset(0, 12));
      // The larger glass must not widen the original label slot.
      final slot = find.ancestor(
        of: find.text('首页'),
        matching: find.byType(FittedBox),
      );
      expect(tester.getSize(slot), const Size(64, 15));
      for (var i = 0; i < 4; i++) {
        expect(tester.getSize(tabs.at(i)), const Size(88, 56));
        await tester.tap(tabs.at(i));
      }
      await tester.longPress(tabs.first);
      expect(holds, 1);
      expect(taps, [0, 1, 2, 3]);
      final fill = markColor();
      final iconColor = tester.widget<Icon>(find.byIcon(Icons.home)).color;
      final labelColor = tester.widget<Text>(find.text('首页')).style!.color;
      progress.value = 0;
      await tester.pumpWidget(host(3));
      // The moving clip must keep the same colors even over intermediate tabs.
      final clip = find.byWidgetPredicate(
        (w) => w is ClipRRect && w.clipper != null,
      );
      for (final position in [0.0, 1.5, 3.0]) {
        progress.value = position;
        await tester.pump();
        expect(markColor(), fill);
        final icons = find.descendant(
          of: clip,
          matching: find.bySubtype<Icon>(),
        );
        final labels = find.descendant(of: clip, matching: find.byType(Text));
        expect(
          tester.widgetList<Icon>(icons).map((w) => w.color),
          List.filled(4, iconColor),
        );
        expect(
          tester.widgetList<Text>(labels).map((w) => w.style!.color),
          List.filled(4, labelColor),
        );
      }
      progress.value = null;
      await tester.pump();
      expect(markColor(), fill);
      expect(tester.widget<Icon>(find.byIcon(Icons.home)).color, iconColor);
      expect(tester.widget<Text>(find.text('配置')).style!.color, labelColor);
      await tester.pumpAndSettle();
      verifySelection(3);
    });
  }

  testWidgets('glass, cutout and clip follow a single interruptible shape', (
    tester,
  ) async {
    final progress = ValueNotifier<double?>(null);
    addTearDown(progress.dispose);
    final taps = <int>[];
    final text = buildSlclashTextTheme();
    Widget host(int index, {bool reduced = false}) => MaterialApp(
      theme: ThemeData(
        extensions: [SurgeTheme.dark(), SurgeTypography.fromTextTheme(text)],
      ),
      home: Center(
        child: SizedBox(
          width: 384,
          child: MediaQuery(
            data: MediaQueryData(
              size: const Size(384, 600),
              disableAnimations: reduced,
            ),
            child: NavShapeScope(
              shape: NavShape.base,
              child: Builder(
                builder: (context) => SurgeBottomNav(
                  currentIndex: index,
                  pageProgress: progress,
                  onTap: taps.add,
                  items: [
                    for (final label in ['首页', '代理', '订阅', '工具'])
                      SurgeBottomNavItem(
                        icon: Icons.home,
                        iconOutlined: Icons.home_outlined,
                        label: label,
                      ),
                  ],
                ).buildForFinish(context, NavFinish.glass, glass04: true),
              ),
            ),
          ),
        ),
      ),
    );
    final lens = find.byType(SurgeSelectionLens);
    final clip = find.byWidgetPredicate(
      (w) => w is ClipRRect && w.clipper != null,
    );
    final tabs = find.byType(InkWell);
    void shape(double width, double height) {
      final rect = tester.getRect(lens);
      expect(rect.width, closeTo(width, .001));
      expect(rect.height, closeTo(height, .001));
      expect(tester.getRect(_mark(22)), rect);
      expect(tester.getSize(tabs.first), const Size(88, 56));
      if (clip.evaluate().isNotEmpty) {
        final mask = tester
            .widget<ClipRRect>(clip)
            .clipper!
            .getClip(tester.getSize(clip));
        expect(
          mask.outerRect.shift(tester.getTopLeft(clip)),
          rectMoreOrLessEquals(rect),
        );
      }
    }

    Future<void> advance(int ms) => tester.pump(Duration(milliseconds: ms));
    await tester.pumpWidget(host(0));
    await tester.pumpAndSettle();
    final start = tester.getCenter(lens);
    final press = await tester.startGesture(start);
    await tester.pump();
    await advance(85);
    shape(76.8, 48);
    expect(tester.getCenter(lens), start);
    await press.up();
    await tester.pump();
    await advance(140);
    shape(80, 50);
    expect(taps, [0]);
    final other = await tester.startGesture(tester.getCenter(tabs.last));
    await tester.pump();
    await advance(85);
    shape(80, 50);
    await other.cancel();
    progress.value = 0;
    await tester.pumpWidget(host(1));
    progress.value = .9;
    await advance(180);
    shape(83.2, 47.5);
    expect(clip, findsOneWidget);
    expect(tester.getCenter(lens).dx, closeTo(start.dx + .9 * 88, .001));
    progress.value = null;
    await advance(180);
    shape(78.8, 51);
    await advance(140);
    shape(80, 50);
    progress.value = 1;
    await tester.pumpWidget(host(0));
    progress.value = .45;
    await advance(74);
    final before = tester.getRect(lens);
    await tester.pumpWidget(host(3));
    expect(tester.getRect(lens), rectMoreOrLessEquals(before));
    await tester.pumpWidget(host(0, reduced: true));
    shape(80, 50);
    expect(tester.getCenter(lens), start);
    expect(clip, findsNothing);
    final quiet = await tester.startGesture(start);
    await advance(100);
    shape(80, 50);
    await quiet.cancel();
    progress.value = 0;
    await tester.pumpWidget(host(3));
    progress.value = 2.8;
    await advance(180);
    shape(85.6, 46);
    progress.value = null;
    await tester.pumpAndSettle();
    shape(80, 50);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets(
    'base tracks actual page position and selects only the destination',
    (tester) async {
      final progress = ValueNotifier<double?>(null);
      addTearDown(progress.dispose);
      final text = buildSlclashTextTheme();
      final taps = <int>[];
      var holds = 0;
      const capture = ValueKey('base-capture');
      Widget host(
        int index, {
        bool lens = false,
        bool disabled = false,
        bool rtl = false,
        double width = 384,
      }) => MaterialApp(
        theme: ThemeData(
          textTheme: text,
          extensions: [SurgeTheme.light(), SurgeTypography.fromTextTheme(text)],
        ),
        home: Center(
          child: RepaintBoundary(
            key: capture,
            child: GestureDetector(
              onLongPress: () => holds++,
              child: SizedBox(
                width: width,
                child: Directionality(
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: MediaQuery(
                    data: MediaQueryData(disableAnimations: disabled),
                    child: NavShapeScope(
                      shape: NavShape.base,
                      child: Builder(
                        builder: (context) {
                          final nav = SurgeBottomNav(
                            currentIndex: index,
                            pageProgress: progress,
                            items: [
                              for (final label in [
                                '首页',
                                '代理',
                                '订阅',
                                'Preferences',
                              ])
                                SurgeBottomNavItem(
                                  icon: Icons.home,
                                  iconOutlined: Icons.home_outlined,
                                  label: label,
                                ),
                            ],
                            onTap: taps.add,
                          );
                          return lens
                              ? nav.buildForFinish(
                                  context,
                                  NavFinish.glass,
                                  glass04: true,
                                )
                              : nav;
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final selection = _mark(22);
      Rect mark() => tester.getRect(selection);
      void verifyMark({required bool moving}) {
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is ClipRRect &&
                w.borderRadius ==
                    const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          findsOneWidget,
        );
        final tab = tester.getRect(find.byType(InkWell).first);
        expect(mark().size, Size(tab.width.clamp(0, 80), 50));
        expect(mark().center.dy, tab.center.dy);
        final clip = find.byWidgetPredicate(
          (w) => w is ClipRRect && w.clipper != null,
        );
        if (!moving) {
          expect(clip, findsNothing);
          return;
        }
        final mask = tester
            .widget<ClipRRect>(clip)
            .clipper!
            .getClip(tester.getSize(clip));
        final bounds = mark().shift(-tester.getTopLeft(clip));
        expect(mask.outerRect, rectMoreOrLessEquals(bounds));
        expect([
          mask.tlRadius,
          mask.trRadius,
          mask.blRadius,
          mask.brRadius,
        ], everyElement(const Radius.circular(22)));
        expect(find.descendant(of: clip, matching: selection), findsNothing);
      }

      Future<List<int>> selectedPixels() async {
        final region = mark()
            .shift(-tester.getTopLeft(find.byKey(capture)))
            .deflate(8);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(capture),
        );
        return (await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(
              format: ImageByteFormat.rawRgba,
            );
            return [
              for (int y = (region.top * 2).ceil(); y < region.bottom * 2; y++)
                for (
                  int x = (region.left * 2).ceil();
                  x < region.right * 2;
                  x++
                )
                  bytes!.getUint32((y * image.width + x) * 4),
            ];
          } finally {
            image.dispose();
          }
        }))!;
      }

      final tabs = find.byType(InkWell);
      double center(int index) => tester.getCenter(tabs.at(index)).dx;
      await tester.pumpWidget(host(0, lens: true));
      await tester.pumpAndSettle();
      final beforeTap = await selectedPixels();
      final weight = tester.widget<Text>(find.text('首页')).style!.fontWeight;
      progress.value = 0;
      await tester.pumpWidget(host(3, lens: true));
      expect(await selectedPixels(), orderedEquals(beforeTap));
      expect(tester.getCenter(find.byIcon(Icons.home).first).dx, center(0));
      expect(
        tester.widgetList<Text>(find.text('首页')).last.style!.fontWeight,
        weight,
      );
      for (var i = 0; i < 4; i++) {
        expect(
          tester
              .getSemantics(tabs.at(i))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          i == 3 ? Tristate.isTrue : Tristate.isFalse,
        );
      }
      Future<void> retarget(double position, int index) async {
        progress.value = position;
        await tester.pump(const Duration(milliseconds: 32));
        final before = await selectedPixels();
        await tester.pumpWidget(host(index, lens: true));
        expect(await selectedPixels(), orderedEquals(before));
      }

      await retarget(.32, 0);
      await retarget(.24, 3);
      await retarget(2.71, 0);
      await retarget(2.62, 3);
      progress.value = 1;
      await tester.pump();
      expect(find.byIcon(Icons.home), findsOneWidget);
      expect(tester.getCenter(find.byIcon(Icons.home)).dx, center(3));
      await retarget(1, 1);
      await tester.pump(const Duration(milliseconds: 120));
      final arrival = await selectedPixels();
      progress.value = null;
      await tester.pump();
      expect(await selectedPixels(), orderedEquals(arrival));
      await tester.pumpWidget(host(0));
      verifyMark(moving: false);
      final initial = mark();
      Finder labels(String text) => find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == text,
      );
      final restingStyle = tester.widget<RichText>(labels('首页')).text.style!;
      expect(restingStyle.decoration, TextDecoration.none);
      progress.value = 0;
      await tester.pumpWidget(host(1));
      expect(mark(), initial);
      progress.value = 0.35;
      await tester.pump(const Duration(milliseconds: 60));
      final partial = mark();
      expect(partial.size, initial.size);
      expect(partial.center.dx, closeTo(center(0) + 88 * 0.35, 0.001));
      // Check resolved text spans, since a Text widget with no explicit
      // decoration could inherit the fallback yellow double underline.
      expect(labels('首页'), findsNWidgets(2));
      for (final label in tester.widgetList<RichText>(labels('首页'))) {
        expect(label.text.style!.decoration, TextDecoration.none);
      }
      final inverted = find.descendant(
        of: find.byWidgetPredicate((w) => w is ClipRRect && w.clipper != null),
        matching: labels('代理'),
      );
      expect(tester.widget<RichText>(inverted).text.style, restingStyle);
      expect(
        tester
            .getSemantics(tabs.at(1))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      verifyMark(moving: true);
      await tester.tap(tabs.first);
      await tester.longPress(tabs.first);
      expect(taps, [0]);
      expect(holds, 1);
      expect(find.bySemanticsLabel('首页'), findsOneWidget);
      await tester.pumpWidget(host(0));
      expect(mark(), partial);
      progress.value = 0.2;
      await tester.pump(const Duration(milliseconds: 60));
      expect(mark().center.dx, lessThan(partial.center.dx));
      progress.value = null;
      await tester.pump();
      expect(mark(), initial);
      progress.value = 0;
      await tester.pumpWidget(host(3));
      final targets = tester.widgetList<InkWell>(tabs).toList();
      for (final position in [0.5, 1.0, 1.5, 2.0, 2.75, 0.25, 3.0]) {
        progress.value = position;
        await tester.pump();
        verifyMark(moving: true);
        expect(mark(), initial.shift(Offset(position * 88, 0)));
        expect(tester.widgetList<InkWell>(tabs), targets);
        expect(find.byIcon(Icons.home), findsOneWidget);
        expect(tester.getCenter(find.byIcon(Icons.home)).dx, center(3));
        final styles = tester
            .widgetList<RichText>(labels('代理'))
            .map((w) => w.text.style!)
            .toList();
        expect(styles.last.fontWeight, styles.first.fontWeight);
        expect(styles.last.color, restingStyle.color);
        expect(styles.last.decoration, TextDecoration.none);
        expect(
          tester
              .getSemantics(tabs.at(1))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isFalse,
        );
        expect(
          tester
              .getSemantics(tabs.at(3))
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
      }
      // The last moving frame has an outlined glyph under the selected
      // foreground. It must not show through the translucent selection.
      final movingPixels = await selectedPixels();
      expect(movingPixels.toSet().length, greaterThan(2));
      progress.value = null;
      await tester.pump();
      expect(mark().center.dx, center(3));
      expect(await selectedPixels(), orderedEquals(movingPixels));
      verifyMark(moving: false);
      await tester.pumpWidget(host(0));
      expect(mark(), initial);
      progress.value = 0.5;
      await tester.pumpWidget(host(1, disabled: true, rtl: true, width: 280));
      expect(mark().center.dx, center(1));
      expect(mark().width, 62);
      verifyMark(moving: false);
      for (final width in [280.0, 336.0, 352.0, 360.0]) {
        progress.value = 1.5;
        await tester.pumpWidget(host(2, rtl: true, width: width));
        await tester.pump(const Duration(milliseconds: 90));
        expect(mark().center.dx, (center(2) + center(1)) / 2);
        verifyMark(moving: true);
        progress.value = null;
        await tester.pump();
        expect(mark().center.dx, center(2));
        verifyMark(moving: false);
      }
    },
  );
}
