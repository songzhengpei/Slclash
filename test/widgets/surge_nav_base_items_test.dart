import 'dart:ui' show Tristate;

import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lab.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:flutter/material.dart';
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
  for (final shape in [NavShape.base, NavShape.beacon]) {
    for (final spec in StaticThemeSpec.values) {
      testWidgets(
        '$shape ${spec.preset} ${spec.brightness} keeps selection and contrast together',
        (tester) async {
          final mode = ValueNotifier(shape);
          addTearDown(mode.dispose);
          final beacon = shape == NavShape.beacon;
          final taps = <int>[];
          var holds = 0;
          final textTheme = buildSlclashTextTheme();
          final surge = SurgeTheme.fromColors(
            spec.colors,
            stateColors: spec.stateColors,
          );
          final surface = Color.alphaBlend(surge.navBar, surge.background);
          Widget host(int index) {
            final nav = SurgeBottomNav(
              currentIndex: index,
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
                brightness: spec.brightness,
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
                      notifier: mode,
                      child: GestureDetector(
                        onLongPress: () => holds++,
                        child: Builder(
                          builder: (context) =>
                              nav.buildForFinish(context, NavFinish.glass),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          final mark = _mark(beacon ? 9 : 16);
          final tabs = find.byType(InkWell);
          void verifySelection(int index) {
            final fill =
                (tester.widget<DecoratedBox>(mark).decoration as BoxDecoration)
                    .color!;
            final icon = tester.widget<Icon>(find.byIcon(Icons.home));
            final label = tester.widget<Text>(
              find.descendant(of: tabs.at(index), matching: find.byType(Text)),
            );
            expect(fill.a, 1);
            expect(_contrast(fill, surface), greaterThanOrEqualTo(3));
            expect(_contrast(icon.color!, fill), greaterThanOrEqualTo(4.5));
            expect(
              _contrast(label.style!.color!, beacon ? surface : fill),
              greaterThanOrEqualTo(4.5),
            );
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

          await tester.pumpWidget(host(0));
          await tester.pumpAndSettle();
          verifySelection(0);
          expect(find.byIcon(Icons.home_outlined), findsNWidgets(3));
          expect(
            tester.getSize(mark),
            beacon ? const Size(32, 27) : const Size(70, 46),
          );
          if (!beacon) {
            final top = tester.getTopLeft(mark).dy;
            expect(tester.getCenter(find.byIcon(Icons.home)).dy - top, 15.5);
            expect(
              tester.getCenter(find.text('首页')).dy - top,
              closeTo(35, 0.01),
            );
          }
          if (beacon) {
            final line = _mark(1.5);
            expect(tester.getSize(line), const Size(32, 3));
            expect(
              tester.getBottomLeft(line).dy,
              lessThan(tester.getTopLeft(mark).dy),
            );
          }
          for (var i = 0; i < 4; i++) {
            expect(tester.getSize(tabs.at(i)), const Size(88, 56));
            await tester.tap(tabs.at(i));
          }
          await tester.longPress(tabs.first);
          expect(holds, 1);
          expect(taps, [0, 1, 2, 3]);
          await tester.pumpWidget(host(3));
          if (beacon) verifySelection(3);
          await tester.pump(const Duration(milliseconds: 80));
          if (beacon) verifySelection(3);
          await tester.pumpAndSettle();
          verifySelection(3);
        },
      );
    }
  }

  testWidgets(
    'base tracks actual page position and selects only the destination',
    (tester) async {
      final mode = ValueNotifier(NavShape.base);
      addTearDown(mode.dispose);
      final progress = ValueNotifier<double?>(null);
      addTearDown(progress.dispose);
      final text = buildSlclashTextTheme();
      Widget host(int index, {bool disabled = false, bool rtl = false}) =>
          MaterialApp(
            theme: ThemeData(
              textTheme: text,
              extensions: [
                SurgeTheme.light(),
                SurgeTypography.fromTextTheme(text),
              ],
            ),
            home: Center(
              child: SizedBox(
                width: rtl ? 280 : 384,
                child: Directionality(
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: MediaQuery(
                    data: MediaQueryData(disableAnimations: disabled),
                    child: NavShapeScope(
                      notifier: mode,
                      child: SurgeBottomNav(
                        currentIndex: index,
                        pageProgress: progress,
                        items: [
                          for (final label in ['首页', '代理', '订阅', 'Preferences'])
                            SurgeBottomNavItem(
                              icon: Icons.home,
                              iconOutlined: Icons.home_outlined,
                              label: label,
                            ),
                        ],
                        onTap: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
      Rect mark() => tester.getRect(_mark(16));
      final tabs = find.byType(InkWell);
      double center(int index) => tester.getCenter(tabs.at(index)).dx;
      await tester.pumpWidget(host(0));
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
      final clip = tester.widget<ClipRRect>(
        find.ancestor(
          of: _mark(16),
          matching: find.byWidgetPredicate(
            (w) => w is ClipRRect && w.clipper != null,
          ),
        ),
      );
      expect(
        clip.clipper!
            .getClip(const Size(352, 56))
            .outerRect
            .shift(tester.getTopLeft(tabs.first)),
        rectMoreOrLessEquals(partial),
      );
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
      for (final position in [0.5, 1.0, 1.5, 2.0, 2.75]) {
        progress.value = position;
        await tester.pump();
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
      progress.value = null;
      await tester.pump();
      expect(mark().center.dx, center(3));
      await tester.pumpWidget(host(0));
      expect(mark(), initial);
      progress.value = 0.5;
      await tester.pumpWidget(host(1, disabled: true, rtl: true));
      expect(mark().center.dx, center(1));
      expect(mark().width, 62);
      progress.value = 1.5;
      await tester.pumpWidget(host(2, rtl: true));
      await tester.pump(const Duration(milliseconds: 90));
      expect(mark().center.dx, inExclusiveRange(center(2), center(1)));
      progress.value = null;
      await tester.pump();
      expect(mark().center.dx, center(2));
    },
  );
}
