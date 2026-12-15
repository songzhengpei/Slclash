import 'dart:ui' as ui;

import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/inherited.dart';
import 'package:fl_clash/widgets/sheet.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_lab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('04 sheets spread silhouettes without changing the color matrix', () {
    const red = .2126 * .12;
    const green = .7152 * .12;
    const blue = .0722 * .12;
    for (final (filter, sigma) in [
      (SurgeGlass.filter, 10.0),
      (SurgeGlass.sheetFilter(false), 24.0),
      (SurgeGlass.sheetFilter(true), 22.0),
    ]) {
      expect(
        filter,
        ui.ImageFilter.compose(
          inner: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          outer: const ColorFilter.matrix([
            1.12 - red, -green, -blue, 0, 0, //
            -red, 1.12 - green, -blue, 0, 0, //
            -red, -green, 1.12 - blue, 0, 0, //
            0, 0, 0, 1, 0,
          ]),
        ),
      );
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      '04 keeps one continuous sheet filter only on layered $brightness',
      (tester) async {
        final dark = brightness == Brightness.dark;
        for (final (finish, enabled) in [
          (SheetFinish.full, true),
          (SheetFinish.layered, false),
          (SheetFinish.layered, true),
        ]) {
          final preview = enabled && finish == SheetFinish.layered;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness),
              home: Center(
                child: SheetSurface(
                  finish: finish,
                  glass04: enabled,
                  color: dark ? Colors.black : Colors.white,
                  header: const SizedBox(height: 54),
                  body: const SizedBox(height: 300),
                ),
              ),
            ),
          );
          final filter = tester.widget<BackdropFilter>(
            find.byType(BackdropFilter),
          );
          expect(
            filter.filter,
            preview
                ? same(SurgeGlass.sheetFilter(dark))
                : ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          );
          final decoration =
              (filter.child! as DecoratedBox).decoration as BoxDecoration;
          final colors = decoration.gradient!.colors;
          expect(colors.first.a, greaterThan(colors.last.a));
          expect(colors[1], colors.last);
          expect(
            colors.last.a,
            preview ? (dark ? .52 : .54) : (dark ? .69 : .76),
          );
          expect(tester.getSize(find.byType(BackdropFilter)).height, 354);
        }
      },
    );
  }

  test('balanced and full-height finishes share the lighter barriers', () {
    for (final brightness in Brightness.values) {
      final dark = brightness == Brightness.dark;
      for (final finish in SheetFinish.values) {
        final outer = sheetBarrierColor(finish, brightness, false);
        final nested = sheetBarrierColor(finish, brightness, true);
        if (const {
          SheetFinish.balanced,
          SheetFinish.full,
          SheetFinish.layered,
        }.contains(finish)) {
          expect(outer?.a, dark ? 0.42 : 0.30);
          expect(nested?.a, dark ? 0.20 : 0.16);
        } else {
          expect(outer, isNull);
          expect(nested, isNull);
        }
      }
    }
  });

  testWidgets('debug keeps the original toolbar and dismiss action', (
    tester,
  ) async {
    final theme = buildSlclashTextTheme();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          textTheme: theme,
          extensions: [
            SurgeTheme.light(),
            SurgeTypography.fromTextTheme(theme),
          ],
        ),
        home: const Scaffold(body: Text('Home')),
      ),
    );
    final context = tester.element(find.text('Home'));
    expect(previewSheetBarrier(context), isNull);
    final closed = showModalBottomSheet<void>(
      context: context,
      builder: (_) => const SheetProvider(
        type: SheetType.bottomSheet,
        child: AdaptiveSheetScaffold(
          materialPreview: true,
          title: 'Import',
          body: SizedBox(height: 80),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SheetSurface), findsNothing);
    expect(tester.widget<AppBar>(find.byType(AppBar)).toolbarHeight, 48);
    await tester.tap(
      find.byTooltip(MaterialLocalizations.of(context).closeButtonTooltip),
    );
    await tester.pumpAndSettle();
    expect(find.text('Import'), findsNothing);
    await closed;
  });

  for (final finish in SheetFinish.values.where(
    (f) => f != SheetFinish.original,
  )) {
    testWidgets('$finish preserves keyboard geometry and limits blur', (
      tester,
    ) async {
      const header = SizedBox(width: double.infinity, height: 64);
      const body = SizedBox(height: 80);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.bottomCenter,
            child: MediaQuery(
              data: const MediaQueryData(
                viewInsets: EdgeInsets.only(bottom: 160),
                viewPadding: EdgeInsets.only(bottom: 20),
              ),
              child: SheetSurface(
                finish: finish,
                color: Colors.white,
                header: header,
                body: body,
              ),
            ),
          ),
        ),
      );
      final surface = find.byType(SheetSurface);
      final rect = tester.getRect(surface);
      expect(rect.height, 64 + 80 + 160 + 20);
      expect(tester.getRect(find.byWidget(body)).bottom, rect.bottom - 180);
      final background = find.descendant(
        of: surface,
        matching: find.byType(ColoredBox),
      );
      final filter = find.byType(BackdropFilter);
      final layered = finish == SheetFinish.layered;
      for (final child in [header, body]) {
        expect(
          SheetGlassScope.of(tester.element(find.byWidget(child))),
          layered,
        );
      }
      if (finish == SheetFinish.full || layered) {
        expect(background, findsNothing);
        expect(filter, findsOneWidget);
        expect(tester.getRect(filter), rect);
        final clip = find.descendant(
          of: surface,
          matching: find.byType(ClipRRect),
        );
        expect(
          tester.widget<ClipRRect>(clip).child,
          same(tester.widget(filter)),
        );
        final decoration =
            tester
                    .widget<DecoratedBox>(
                      find.descendant(
                        of: filter,
                        matching: find.byType(DecoratedBox),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        expect(decoration.gradient!.colors.every((c) => c.a < 1), isTrue);
        return;
      }
      expect(tester.widget<ColoredBox>(background).color, Colors.white);
      expect(
        tester.getRect(background),
        Rect.fromLTRB(rect.left, rect.top + 64, rect.right, rect.bottom),
      );
      if (finish == SheetFinish.matte) {
        expect(filter, findsNothing);
      } else {
        final clip = find.descendant(
          of: surface,
          matching: find.byType(ClipRect),
        );
        expect(tester.getRect(clip), tester.getRect(find.byWidget(header)));
        expect(find.descendant(of: clip, matching: filter), findsOneWidget);
      }
    });
  }
}
