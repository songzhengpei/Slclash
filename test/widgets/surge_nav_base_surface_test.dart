import 'dart:ui' as ui;

import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:fl_clash/widgets/surge/surge_nav_lab.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Rasterize on clear pixels to isolate the selection from the blurred bar.
Future<void> _checkClearMark(WidgetTester tester, Finder mark) async {
  final box = tester.widget<DecoratedBox>(mark);
  final decoration = box.decoration as BoxDecoration;
  expect(decoration.gradient, isNull);
  expect(decoration.boxShadow, isNull);
  final border = decoration.border! as Border;
  expect(border.isUniform, isTrue);
  expect(border.top.width, inExclusiveRange(0, 1));
  expect(border.top.strokeAlign, BorderSide.strokeAlignInside);
  expect(
    find.descendant(of: mark, matching: find.byType(CustomPaint)),
    findsNothing,
  );
  final size = tester.getSize(mark);
  final recorder = ui.PictureRecorder();
  final painter = decoration.createBoxPainter();
  painter.paint(
    Canvas(recorder)..scale(2),
    Offset.zero,
    ImageConfiguration(size: size),
  );
  painter.dispose();
  final picture = recorder.endRecording();
  addTearDown(picture.dispose);
  final width = (size.width * 2).round();
  final pixels = await tester.runAsync(() async {
    final image = await picture.toImage(width, (size.height * 2).round());
    try {
      return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      image.dispose();
    }
  });
  final height = (size.height * 2).round();
  int rgba(int x, int y) => pixels!.getUint32((y * width + x) * 4);
  final center = rgba(width ~/ 2, height ~/ 2);
  expect(center & 255, inInclusiveRange(6, 21));
  expect(rgba(width ~/ 2, 0) & 255, greaterThan(center & 255));
  // All four corners should match the center just inside the hairline.
  final shape = RRect.fromRectAndRadius(
    Offset.zero & size,
    const Radius.circular(22),
  );
  final interior = shape.deflate(1.5);
  final exterior = shape.inflate(.5);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final point = Offset((x + .5) / 2, (y + .5) / 2);
      final pixel = rgba(x, y);
      if (interior.contains(point) && pixel != center) {
        fail('Uneven glass at $point');
      }
      if (!exterior.contains(point) && pixel != 0) {
        fail('Selection spilled past the rounded corner at $point');
      }
    }
  }
}

void main() {
  for (final shape in [NavShape.base, NavShape.beacon]) {
    for (final (safe, glass04) in [
      for (final inset in [0.0, 4.0, 9.0, 24.0]) (inset, SurgeGlass.enabled),
      (0.0, true),
      (24.0, true),
    ]) {
      testWidgets(
        '$shape covers the inset and masks both shoulders (safe $safe, 04=$glass04)',
        (tester) async {
          final notifier = ValueNotifier(shape);
          addTearDown(notifier.dispose);
          final dark = safe > 0;
          final taps = <int>[];
          final nav = SurgeBottomNav(
            currentIndex: 0,
            onTap: taps.add,
            items: [
              for (final label in ['仪表盘', '代理', '配置', '工具'])
                SurgeBottomNavItem(
                  icon: Icons.home,
                  iconOutlined: Icons.home_outlined,
                  label: label,
                ),
            ],
          );
          final text = buildSlclashTextTheme();
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                brightness: dark ? Brightness.dark : Brightness.light,
                textTheme: text,
                extensions: [
                  dark ? SurgeTheme.dark() : SurgeTheme.light(),
                  SurgeTypography.fromTextTheme(text),
                ],
              ),
              home: Align(
                alignment: Alignment.bottomLeft,
                child: SizedBox(
                  width: 384,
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
                            size: const Size(384, 600),
                            viewPadding: EdgeInsets.only(bottom: safe),
                          ),
                          child: NavShapeScope(
                            notifier: notifier,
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
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final top = 600.0 - 56 - (safe < 9 ? 9 : safe);
          final filter = find.byType(BackdropFilter);
          expect(filter, findsOneWidget);
          final base = shape == NavShape.base;
          final lightGlass = glass04 && base;
          final sigma = base ? 12.0 : 9.0;
          expect(
            tester.widget<BackdropFilter>(filter).filter,
            lightGlass
                ? same(SurgeGlass.filter)
                : ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          );
          final shoulder = find
              .ancestor(
                of: filter,
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is CustomPaint && widget.foregroundPainter != null,
                ),
              )
              .first;
          final painter = tester
              .widget<CustomPaint>(shoulder)
              .foregroundPainter!;
          void paintShoulder(Canvas canvas) =>
              painter.paint(canvas, tester.getSize(shoulder));
          final surge = SurgeTheme.of(tester.element(shoulder));
          final shadowAlpha = base
              ? (dark ? 0.18 : 0.075)
              : (dark ? 0.32 : 0.14);
          expect(paintShoulder, paintsExactlyCountTimes(#drawPath, 2));
          expect(
            paintShoulder,
            paints
              ..path(
                style: PaintingStyle.stroke,
                color: surge.shadow.withValues(alpha: shadowAlpha),
                strokeWidth: base ? 2 : 3,
                hasMaskFilter: true,
              )
              ..path(
                style: PaintingStyle.stroke,
                color: surge.separator,
                strokeWidth: surge.spacing.hairline,
                hasMaskFilter: false,
              ),
          );
          expect(
            paintShoulder,
            paints..something((method, args) {
              if (method != #drawPath) return false;
              final top = (args.first as Path).getBounds().top;
              final shadow = args.last as Paint;
              return shadow.maskFilter ==
                      ui.MaskFilter.blur(ui.BlurStyle.normal, base ? 2 : 3) &&
                  (top - (12 + surge.spacing.hairline / 2 - (base ? 0.65 : 1)))
                          .abs() <
                      0.001;
            }),
          );
          expect(tester.getRect(filter), Rect.fromLTRB(0, top, 384, 600));
          final clip = find.ancestor(
            of: filter,
            matching: find.byType(ClipRRect),
          );
          expect(
            tester.widget<ClipRRect>(clip).borderRadius,
            const BorderRadius.vertical(top: Radius.circular(22)),
          );
          final tint =
              tester.widget<BackdropFilter>(filter).child! as DecoratedBox;
          final gradient = (tint.decoration as BoxDecoration).gradient!;
          expect(
            gradient.colors[1].a,
            closeTo(
              lightGlass
                  ? (dark ? .36 : .32)
                  : base
                  ? (dark ? 0.76 : 0.72)
                  : 0.85,
              0.001,
            ),
          );
          expect(gradient.stops, [0, .55, 1]);
          expect(gradient.colors.first.a, greaterThan(gradient.colors[1].a));
          expect(gradient.colors.last.a, 1);
          if (lightGlass) {
            final surface = Color.alphaBlend(surge.navBar, surge.background);
            final baseColor = Color.lerp(
              surface,
              surge.fill,
              dark ? .28 : .35,
            )!;
            expect(
              gradient.colors.first,
              Color.alphaBlend(
                Colors.white.withValues(alpha: dark ? .018 : .18),
                baseColor.withValues(alpha: dark ? .52 : .44),
              ),
            );
            expect(gradient.colors.last, Color.lerp(baseColor, surface, .35));
          }

          final mask = find.byWidgetPredicate(
            (widget) => widget is IgnorePointer && widget.child is CustomPaint,
          );
          expect(tester.getRect(mask), Rect.fromLTRB(0, top - 12, 384, 600));
          expect(
            mask,
            paints..path(
              includes: const [Offset(2, 14), Offset(382, 14), Offset(192, 10)],
              excludes: [
                const Offset(192, 15),
                const Offset(192, 40),
                Offset(192, 600 - top + 9),
              ],
            ),
          );
          // Sample only the mask at 2x to locate the first opaque half-dp.
          final fade = tester.widget<IgnorePointer>(mask).child! as CustomPaint;
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder)..scale(2);
          fade.painter!.paint(canvas, tester.getSize(mask));
          final picture = recorder.endRecording();
          addTearDown(picture.dispose);
          final pixels = await tester.runAsync(() async {
            final image = await picture.toImage(1, 24);
            try {
              return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            } finally {
              image.dispose();
            }
          });
          final opaqueRow = base ? 15 : 20;
          expect(pixels!.getUint8((opaqueRow - 1) * 4 + 3), lessThan(255));
          for (var row = opaqueRow; row < 24; row++) {
            expect(pixels.getUint8(row * 4 + 3), 255);
          }
          final targets = find.byType(InkWell);
          final centerY = base ? (top + 600 - safe) / 2 : top + 28;
          if (base) {
            final mark = find.byWidgetPredicate((widget) {
              if (widget is! DecoratedBox) return false;
              final decoration = widget.decoration;
              return decoration is BoxDecoration &&
                  decoration.color != null &&
                  decoration.borderRadius == BorderRadius.circular(22);
            });
            expect(
              tester.getRect(mark),
              Rect.fromCenter(
                center: Offset(60, centerY),
                width: 80,
                height: 50,
              ),
            );
            final markDecoration =
                tester.widget<DecoratedBox>(mark).decoration as BoxDecoration;
            expect(markDecoration.color!.a, lightGlass ? .035 : .06);
            expect(markDecoration.border!.top.width, .6);
            expect(
              markDecoration.border!.top.color,
              Color(dark ? 0x22C5DCF1 : 0x22738BA4),
            );
            if (safe == 0 || safe == 24) {
              await _checkClearMark(tester, mark);
            }
          }
          for (var i = 0; i < 4; i++) {
            expect(
              tester.getRect(targets.at(i)),
              Rect.fromLTWH(16.0 + i * 88, centerY - 28, 88, 56),
            );
            await tester.tap(targets.at(i));
          }
          await tester.tapAt(Offset(60, centerY - 28.5));
          await tester.tapAt(Offset(60, centerY + 27.5));
          await tester.tapAt(Offset(60, centerY + 28.5));
          await tester.tapAt(Offset(2, top + 2));
          await tester.tapAt(const Offset(192, 599));
          expect(taps, [0, 1, 2, 3, -1, 0, -1, -1, -1]);
        },
      );
    }
  }
}
