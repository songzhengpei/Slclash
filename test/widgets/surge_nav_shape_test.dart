import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lab.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final shape in [NavShape.floating, NavShape.dock, NavShape.integrated]) {
    for (final narrow in [false, true]) {
      testWidgets(
        '$shape narrow=$narrow samples only the bar and keeps four targets',
        (tester) async {
          final width = narrow ? 280.0 : 384.0;
          final safe = narrow ? 24.0 : 0.0;
          final floating = shape == NavShape.floating;
          final dock = shape == NavShape.dock;
          final inset = floating ? (narrow ? 7.0 : 38.0) : 0.0;
          final bottom = narrow
              ? safe
              : (floating ? 14.0 : (dock ? 8.0 : 10.0));
          final height = floating ? 54.0 : 56.0;
          final top = 600 - height - bottom;
          final notifier = ValueNotifier(shape);
          addTearDown(notifier.dispose);
          final taps = <int>[];
          final textTheme = buildSlclashTextTheme();
          Widget host(int index) {
            final nav = SurgeBottomNav(
              currentIndex: index,
              onTap: taps.add,
              items: [
                for (final label in ['首页', '代理', '订阅', 'Preferences'])
                  SurgeBottomNavItem(
                    icon: Icons.home,
                    iconOutlined: Icons.home_outlined,
                    label: label,
                  ),
              ],
            );
            return MaterialApp(
              theme: ThemeData(
                textTheme: textTheme,
                brightness: narrow ? Brightness.dark : Brightness.light,
                extensions: [
                  narrow ? SurgeTheme.dark() : SurgeTheme.light(),
                  SurgeTypography.fromTextTheme(textTheme),
                ],
              ),
              home: Align(
                alignment: Alignment.bottomLeft,
                child: SizedBox(
                  width: width,
                  height: 600,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => taps.add(-1),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: MediaQuery(
                          data: MediaQueryData(
                            size: Size(width, 600),
                            viewPadding: EdgeInsets.only(bottom: safe),
                            textScaler: TextScaler.linear(narrow ? 1.5 : 1),
                          ),
                          child: NavShapeScope(
                            notifier: notifier,
                            child: Builder(
                              builder: (context) =>
                                  nav.buildForFinish(context, NavFinish.glass),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          await tester.pumpWidget(host(0));
          expect(
            tester.getRect(find.byType(BackdropFilter)),
            Rect.fromLTWH(
              inset,
              top,
              width - 2 * inset,
              floating ? height : height + bottom,
            ),
          );
          final mask = find.byWidgetPredicate(
            (widget) => widget is IgnorePointer && widget.child is CustomPaint,
          );
          expect(
            mask,
            paints..path(
              includes: [
                const Offset(2, 6),
                if (floating) Offset(width / 2, 12 + height + 2),
              ],
              excludes: [
                Offset(width / 2, 30),
                if (!floating) Offset(width / 2, 12 + height + 2),
              ],
            ),
          );
          final targets = find.byType(InkWell);
          expect(targets, findsNWidgets(4));
          final itemInset = floating ? inset + 5 : (dock ? 12.0 : 18.0);
          final itemWidth = (width - 2 * itemInset) / 4;
          for (var i = 0; i < 4; i++) {
            final rect = tester.getRect(targets.at(i));
            expect(
              rect,
              Rect.fromLTWH(itemInset + i * itemWidth, top, itemWidth, height),
            );
            expect(rect.shortestSide, greaterThanOrEqualTo(48));
            await tester.tap(targets.at(i));
          }
          await tester.tapAt(Offset(width / 2, 599));
          await tester.tapAt(Offset(2, top - 3));
          expect(taps, [0, 1, 2, 3, -1, -1]);
          final indicator = find.byType(AnimatedPositioned);
          final initial = tester.getRect(indicator);
          expect(initial.center.dx, itemInset + itemWidth / 2);
          expect(initial.height, floating ? 44 : (dock ? 28 : 48));
          if (dock) {
            expect(initial.center, tester.getCenter(find.byIcon(Icons.home)));
            expect(
              initial.bottom,
              lessThanOrEqualTo(tester.getTopLeft(find.text('首页')).dy),
            );
          }
          if (!narrow && !floating) expect(initial.width, dock ? 56 : 72);
          await tester.pumpWidget(host(3));
          await tester.pumpAndSettle();
          expect(
            tester.getRect(indicator),
            initial.shift(Offset(3 * itemWidth, 0)),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
