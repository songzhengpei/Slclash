import 'dart:ui' show Tristate;

import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('sheet glass changes only painted surfaces in $brightness', (
      tester,
    ) async {
      final surge = brightness == Brightness.dark
          ? SurgeTheme.dark()
          : SurgeTheme.light();
      final textTheme = buildSlclashTextTheme();
      var taps = 0;
      var toggled = false;
      Widget host(bool glass) {
        final controls = Column(
          children: [
            for (final selected in [true, false])
              SurgeSelectableRow(
                selected: selected,
                presentation: SurgeSelectionPresentation.menu,
                showBorder: true,
                selectedBorderWidth: 1,
                onTap: () => taps++,
                child: SizedBox(
                  height: 44,
                  child: Center(child: Text(selected ? 'A' : 'B')),
                ),
              ),
            const SurgeCard(child: Text('Subscribe')),
            SoftOsSheetActionTemplate(
              surfaceColor: surge.card,
              child: Row(
                children: [
                  SoftOsActionButton(
                    icon: SurgeIcons.close,
                    compact: true,
                    onPressed: () => taps++,
                  ),
                  const SoftOsActionButton(
                    icon: SurgeIcons.confirm,
                    compact: true,
                    onPressed: null,
                  ),
                ],
              ),
            ),
            SoftOsActionButton(
              key: const ValueKey('outside-title'),
              icon: SurgeIcons.close,
              onPressed: () {},
            ),
            Builder(
              builder: (context) => TextField(
                decoration: surgeInputDecoration(context, hintText: 'URL'),
              ),
            ),
            SurgeToggleFieldRow(
              label: 'Update',
              value: false,
              onChanged: (value) => toggled = value,
            ),
          ],
        );
        return MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            textTheme: textTheme,
            extensions: [surge, SurgeTypography.fromTextTheme(textTheme)],
          ),
          home: Scaffold(
            body: glass ? SheetGlassScope(child: controls) : controls,
          ),
        );
      }

      List<BoxDecoration> surfaces() => tester
          .widgetList<Ink>(find.byType(Ink))
          .map((ink) => ink.decoration)
          .whereType<BoxDecoration>()
          .toList();
      InputDecoration field() =>
          tester.widget<TextField>(find.byType(TextField)).decoration!;
      final rows = find.byType(SurgeSelectableRow);
      final buttons = find.descendant(
        of: find.byType(SoftOsSheetActionTemplate),
        matching: find.byType(SoftOsActionButton),
      );
      Icon iconOf(Finder target) => tester.widget<Icon>(
        find.descendant(of: target, matching: find.byType(Icon)),
      );
      final outside = find.byKey(const ValueKey('outside-title'));
      final targets = [
        rows.first,
        rows.last,
        buttons.first,
        buttons.last,
        find.byType(SurgeCard),
        find.byType(TextField),
        find.byType(SurgeToggleFieldRow),
      ];
      await tester.pumpWidget(host(false));
      final sizes = targets.map(tester.getSize).toList();
      final ordinary = field();
      final close = iconOf(buttons.first);
      final disabled = iconOf(buttons.last);
      final metrics = SoftOsMetrics.of(tester.element(buttons.first));
      expect(close.size, metrics.value(surge.controls.actionIconSize));
      expect(
        surfaces().take(3).map((surface) => surface.gradient),
        everyElement(isNull),
      );

      await tester.pumpWidget(host(true));
      await tester.pumpAndSettle();
      expect(targets.map(tester.getSize), sizes);
      expect(iconOf(buttons.first).size, metrics.value(21));
      expect(
        iconOf(buttons.first).color,
        surge.textPrimary.withValues(alpha: 1),
      );
      expect(iconOf(buttons.last).size, disabled.size);
      expect(iconOf(buttons.last).color, disabled.color);
      expect(iconOf(outside).size, close.size);
      expect(iconOf(outside).color, close.color);
      expect(find.byType(BackdropFilter), findsNothing);
      final glass = surfaces();
      for (final surface in glass.take(3)) {
        final gradient = surface.gradient! as LinearGradient;
        expect(gradient.colors.first.a, greaterThan(gradient.colors.last.a));
        expect(gradient.colors.every((color) => color.a < 1), isTrue);
      }
      expect(glass[0].gradient, isNot(glass[1].gradient));
      expect(glass[0].border!.top.width, 1);
      expect(
        tester
            .getSemantics(rows.first)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(field().fillColor!.a, lessThan(1));
      expect(field().focusedBorder, ordinary.focusedBorder);
      expect(field().errorBorder, ordinary.errorBorder);
      for (final target in [
        buttons.first,
        buttons.last,
        find.byType(SurgeToggleFieldRow),
      ]) {
        final decorations = tester.widgetList<DecoratedBox>(
          find.descendant(of: target, matching: find.byType(DecoratedBox)),
        );
        final surface = decorations
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .firstWhere((box) => box.gradient != null);
        if (tester.widget(target) is SoftOsActionButton) {
          final edge = surface.border!.top.color;
          expect(
            edge.computeLuminance(),
            brightness == Brightness.dark ? 1 : 0,
          );
          expect(edge.a, inExclusiveRange(0.1, 0.4));
          expect(surface.boxShadow, isNotEmpty);
        }
      }
      await tester.tap(rows.first);
      await tester.tap(buttons.first);
      await tester.tap(buttons.last, warnIfMissed: false);
      await tester.tap(find.text('Update'));
      expect(toggled, isTrue);
      expect(taps, 2);
      await tester.pumpAndSettle();
    });
  }
}
