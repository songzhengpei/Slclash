import 'dart:ui' show Tristate;

import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/widgets/surge/dashboard_control_finish.dart';
import 'package:fl_clash/widgets/surge/dashboard_frosted_surface.dart';
import 'package:fl_clash/widgets/surge/surge_pressable.dart';
import 'package:fl_clash/widgets/surge/surge_segmented_control.dart';
import 'package:fl_clash/widgets/surge/surge_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _labels = ['Rule', 'Direct', 'Global'];

Future<void> _pumpControl(
  WidgetTester tester, {
  DashboardControlFinish? finish,
  ColorScheme? scheme,
  SurgeColors? palette,
  TextDirection direction = TextDirection.ltr,
  bool reduceMotion = false,
  double width = 306,
  List<String> labels = _labels,
  ValueChanged<int>? onChanged,
}) async {
  var selected = 0;
  final colors = palette ?? StaticThemeSpec.grayBlackLight.colors;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme ?? StaticThemeSpec.grayBlackLight.colorScheme,
      ),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Directionality(
          textDirection: direction,
          child: Center(
            child: SizedBox(
              width: width,
              child: StatefulBuilder(
                builder: (context, setState) =>
                    SurgeSlidingSegmentedControl<int>(
                      dashboardStyle: true,
                      finish: finish,
                      value: selected,
                      items: [
                        for (final (i, label) in labels.indexed)
                          SurgeSegmentedItem(value: i, label: label),
                      ],
                      onChanged: (index) {
                        setState(() => selected = index);
                        onChanged?.call(index);
                      },
                      height: 34,
                      padding: const EdgeInsets.all(3),
                      backgroundColor: colors.fill,
                      selectedSurfaceColor: colors.elevatedCard,
                      selectedColor: colors.textPrimary,
                      unselectedColor: colors.textSecondary,
                      outerRadius: 26,
                      selectedRadius: 24,
                      labelStyle: const TextStyle(fontSize: 14),
                      selectedLabelStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final _control = find.byType(SurgeSlidingSegmentedControl<int>);
final _thumb = find
    .descendant(of: _control, matching: find.byType(DecoratedBox))
    .last;

void main() {
  for (final finish in DashboardControlFinish.values) {
    group(finish.name, () {
      testWidgets('all three slots accept edge taps, including reselection', (
        tester,
      ) async {
        final taps = <int>[];
        await _pumpControl(tester, finish: finish, onChanged: taps.add);
        final track = tester.getRect(_control);
        expect(track.size, const Size(306, 34));
        expect(find.byType(InkWell), findsNothing);
        for (final button in tester.widgetList<SurgePressable>(
          find.byType(SurgePressable),
        )) {
          expect(button.compact, isTrue);
          expect(button.scaleFeedback, isFalse);
          expect(button.overlayOpacity, .06);
        }
        for (final index in [0, 1, 2, 0]) {
          await tester.tapAt(
            track.topLeft + Offset(51 + index * 102.0, index == 1 ? 33 : 1),
          );
          await tester.pumpAndSettle();
          final thumb = tester.getRect(_thumb);
          expect(thumb.size, const Size(100, 28));
          expect(thumb.topLeft, track.topLeft + Offset(3 + index * 100.0, 3));
          expect(tester.getCenter(find.text(_labels[index])), thumb.center);
          for (final (i, label) in _labels.indexed) {
            final flags = tester
                .getSemantics(find.text(label))
                .getSemanticsData()
                .flagsCollection;
            expect(flags.isButton, isTrue);
            expect(
              flags.isSelected,
              i == index ? Tristate.isTrue : Tristate.isFalse,
            );
          }
        }
        expect(taps, [0, 1, 2, 0]);
      });

      testWidgets(
        'RTL mirrors the slider and reduced motion snaps to the new slot',
        (tester) async {
          await _pumpControl(
            tester,
            finish: finish,
            direction: TextDirection.rtl,
            reduceMotion: true,
          );
          final track = tester.getRect(_control);
          expect(tester.getRect(_thumb).right, track.right - 3);
          expect(tester.getCenter(find.text('Rule')), tester.getCenter(_thumb));
          await tester.tap(find.text('Global'));
          await tester.pump();
          expect(tester.getRect(_thumb).left, track.left + 3);
          expect(
            tester.getCenter(find.text('Global')),
            tester.getCenter(_thumb),
          );
          await tester.pumpAndSettle();
        },
      );

      testWidgets('narrow slots truncate long labels and still slide', (
        tester,
      ) async {
        const labels = [
          'Select by rule',
          'Connect directly',
          'All traffic through proxy',
        ];
        await _pumpControl(tester, finish: finish, width: 156, labels: labels);
        for (final label in labels) {
          final text = tester.widget<Text>(find.text(label));
          expect(text.maxLines, 1);
          expect(text.overflow, TextOverflow.ellipsis);
        }
        final start = tester.getRect(_thumb).left;
        await tester.tap(find.text(labels.last));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          tester.getRect(_thumb).left,
          inExclusiveRange(start, start + 100),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(_thumb).left, start + 100);
        expect(tester.takeException(), isNull);
      });
    });
  }

  void checkContrast(
    String name,
    ColorScheme scheme,
    SurgeColors colors, {
    bool preset = false,
  }) {
    testWidgets('thumb stands out in $name ${scheme.brightness}', (
      tester,
    ) async {
      await _pumpControl(tester, scheme: scheme, palette: colors);
      final track = find
          .descendant(of: _control, matching: find.byType(DecoratedBox))
          .first;
      final originalTrack = tester.widget<DecoratedBox>(track).decoration;
      final originalThumb = tester.widget<DecoratedBox>(_thumb).decoration;
      for (final finish in DashboardControlFinish.values) {
        await _pumpControl(
          tester,
          scheme: scheme,
          palette: colors,
          finish: finish,
        );
        final background =
            tester.widget<DecoratedBox>(track).decoration as BoxDecoration;
        final decoration =
            tester.widget<DecoratedBox>(_thumb).decoration as BoxDecoration;
        final gradient = decoration.gradient! as LinearGradient;
        expect(decoration.border, isNotNull);
        expect(decoration.boxShadow, isNotEmpty);
        expect(
          gradient.colors.first.computeLuminance(),
          greaterThan(gradient.colors.last.computeLuminance()),
        );
        final glass = finish == DashboardControlFinish.glass;
        final frosted = find.byType(DashboardFrostedSurface);
        if (glass) {
          final bed = tester.widget<DashboardFrostedSurface>(frosted);
          expect(bed.track, isTrue);
          expect(bed.base, colors.fill);
          expect(tester.getRect(frosted), tester.getRect(_control));
          expect(gradient.colors.every((color) => color.a < .95), isTrue);
          expect(decoration.boxShadow, hasLength(1));
          expect(decoration.boxShadow!.single.color.a, lessThan(.15));
          expect((decoration.border! as Border).top.width, .5);
          expect(background.boxShadow, isNull);
          expect(decoration, isNot(originalThumb));
        } else {
          expect(frosted, findsNothing);
          expect(background, originalTrack);
          expect(decoration, originalThumb);
        }
        // Check every stop under the labels, including while the thumb slides.
        final trackColors = glass
            ? background.gradient!.colors.map(
                (color) => Color.alphaBlend(color, colors.card),
              )
            : [colors.fill];
        if (glass && preset) {
          // Keep the average stop visibly off the card, but quieter than
          // the solid fill. Individual reflections may cross that threshold.
          final card = colors.card.computeLuminance();
          final fill = colors.fill.computeLuminance();
          final mean =
              trackColors
                  .map((color) => color.computeLuminance())
                  .reduce((a, b) => a + b) /
              trackColors.length;
          expect((mean - card) / (fill - card), inExclusiveRange(.35, 1));
        }
        final thumbColors = [
          for (final bed in trackColors)
            for (final color in gradient.colors)
              Color.alphaBlend(
                color,
                Color.alphaBlend(decoration.boxShadow!.single.color, bed),
              ),
        ];
        for (final surface in thumbColors) {
          for (final bed in trackColors) {
            expect(
              surface.computeLuminance(),
              greaterThan(bed.computeLuminance()),
            );
          }
        }
        for (final surface in [...trackColors, ...thumbColors]) {
          for (final label in _labels) {
            final foreground = DefaultTextStyle.of(
              tester.element(find.text(label)),
            ).style.color!;
            final a = foreground.computeLuminance() + .05;
            final b = surface.computeLuminance() + .05;
            expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
          }
        }
      }
    });
  }

  for (final theme in StaticThemeSpec.values) {
    checkContrast(
      theme.preset.name,
      theme.colorScheme,
      theme.colors,
      preset: true,
    );
  }
  for (final variant in [
    DynamicSchemeVariant.monochrome,
    DynamicSchemeVariant.tonalSpot,
    DynamicSchemeVariant.content,
  ]) {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4DA3FF),
        brightness: brightness,
        dynamicSchemeVariant: variant,
      );
      checkContrast(variant.name, scheme, SurgeColors.fromColorScheme(scheme));
    }
  }
}
