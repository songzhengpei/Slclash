import 'dart:ui' show Tristate;

import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void checkSelection(String name, ColorScheme scheme) {
    testWidgets('neutral menu selection in $name ${scheme.brightness}', (
      tester,
    ) async {
      final dark = scheme.brightness == Brightness.dark;
      final rows = Column(
        children: [
          for (final selected in [true, false])
            SurgeSelectableRow(
              presentation: SurgeSelectionPresentation.menu,
              selected: selected,
              selectedBorderWidth: 1,
              child: const SizedBox(height: 44),
            ),
          const SurgeSelectableRow(
            presentation: SurgeSelectionPresentation.menu,
            position: SurgeSelectableRowPosition.first,
            selected: true,
            child: SizedBox(height: 44),
          ),
          const SurgeSelectableRow(selected: true, child: SizedBox(height: 44)),
        ],
      );
      Widget host(bool glass) => MaterialApp(
        theme: ThemeData(
          colorScheme: scheme,
          extensions: [SurgeTheme.fromColorScheme(scheme)],
        ),
        home: Scaffold(body: glass ? SheetGlassScope(child: rows) : rows),
      );
      List<BoxDecoration> surfaces() => tester
          .widgetList<Ink>(find.byType(Ink))
          .map((ink) => ink.decoration as BoxDecoration)
          .toList();

      await tester.pumpWidget(host(false));
      final ordinary = surfaces();
      Color typeColor(bool selected) => sheetMenuTypeColor(
        tester.element(find.byType(SurgeSelectableRow).first),
        selected: selected,
      );
      expect(typeColor(true), scheme.onSurfaceVariant);
      expect(ordinary.map((surface) => surface.gradient), everyElement(isNull));
      await tester.pumpWidget(host(true));
      expect(typeColor(false), scheme.onSurfaceVariant);
      final label = typeColor(true);
      if (!dark || scheme.onSurfaceVariant.computeLuminance() >= .62) {
        expect(label, scheme.onSurfaceVariant);
      }
      if (dark) {
        final luminance = Color(label.toARGB32()).computeLuminance();
        expect(luminance, greaterThanOrEqualTo(.62));
        expect(luminance, lessThan(scheme.onSurface.computeLuminance()));
        // Allow a brighter backdrop than the observed dark URL row.
        const background = Color(0xFF555555);
        expect(
          (luminance + .05) / (background.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
      final glass = surfaces();
      expect(glass.skip(2), ordinary.skip(2));
      expect(find.byType(BackdropFilter), findsNothing);
      final selected = glass.first;
      expect(selected.boxShadow, isNull);
      final edge = selected.border!.top;
      expect(edge.width, 1);
      expect(edge.color.withValues(alpha: 1), scheme.primary);
      expect(edge.color.a, inInclusiveRange(.25, .43));
      if (name == 'monochrome') expect(edge.color.a, lessThan(.30));

      // The neighboring unselected row must retain its existing glass.
      final base = Colors.white.withValues(alpha: dark ? .07 : .34);
      final normal = glass[1].gradient! as LinearGradient;
      expect(normal.stops, [0, .06, .56, 1]);
      expect(normal.colors, [
        Color.alphaBlend(
          Colors.white.withValues(alpha: dark ? .20 : .57),
          base,
        ),
        Color.alphaBlend(
          Colors.white.withValues(alpha: dark ? .05 : .18),
          base,
        ),
        base,
        Colors.white.withValues(alpha: base.a * .72),
      ]);
      final gradient = selected.gradient! as LinearGradient;
      expect(gradient.stops![1], greaterThan(.1));
      expect(
        gradient.colors[2].a,
        dark ? inInclusiveRange(.125, .145) : inInclusiveRange(.68, .76),
      );
      var previous = 1.0;
      for (final color in gradient.colors) {
        expect(color.withValues(alpha: 1), Colors.white);
        expect(color.a, lessThan(previous));
        previous = color.a;
      }
      final backdrop = dark ? const Color(0xFF303030) : const Color(0xFFE4E4E4);
      double middle(LinearGradient gradient) =>
          Color.alphaBlend(gradient.colors[2], backdrop).computeLuminance();
      expect(middle(gradient), greaterThan(middle(normal)));
    });
  }

  for (final theme in StaticThemeSpec.values) {
    checkSelection(theme.preset.name, theme.colorScheme);
  }
  for (final brightness in Brightness.values) {
    for (final variant in [
      DynamicSchemeVariant.monochrome,
      DynamicSchemeVariant.tonalSpot,
      DynamicSchemeVariant.content,
    ]) {
      checkSelection(
        variant.name,
        ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: brightness,
          dynamicSchemeVariant: variant,
        ),
      );
    }
  }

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
        find.descendant(of: target, matching: find.bySubtype<Icon>()),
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
