import 'dart:ui' show Tristate;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_control_dock.dart';
import 'package:fl_clash/widgets/surge/dashboard_control_finish.dart';
import 'package:fl_clash/widgets/surge/dashboard_frosted_surface.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:fl_clash/widgets/surge/surge_pressable.dart';
import 'package:fl_clash/widgets/surge/surge_selection_lens.dart';
import 'package:fl_clash/widgets/surge/surge_segmented_control.dart';
import 'package:fl_clash/widgets/surge/surge_theme_extension.dart';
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
  bool glass04 = false,
  bool lightModeThumb = false,
  double width = 306,
  double height = 34,
  double? trackHeight,
  List<String> labels = _labels,
  ValueChanged<int>? onChanged,
}) async {
  var selected = 0;
  final colors = palette ?? StaticThemeSpec.grayBlackLight.colors;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme ?? StaticThemeSpec.grayBlackLight.colorScheme,
        extensions: [SurgeTheme.fromColors(colors)],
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
                      lightModeThumb: lightModeThumb,
                      glass04: glass04,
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
                      height: height,
                      trackHeight: trackHeight,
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
  testWidgets(
    'slim dashboard track retains full edge hits and one moving lens',
    (tester) async {
      final calls = <int>[];
      await _pumpControl(
        tester,
        finish: DashboardControlFinish.glass,
        glass04: true,
        lightModeThumb: true,
        height: 44,
        trackHeight: 34,
        onChanged: calls.add,
      );
      final bounds = tester.getRect(_control);
      final track = tester.getRect(find.byType(DashboardFrostedSurface));
      expect(bounds.height, 44);
      expect(track.height, 34);
      expect(track.center, bounds.center);
      for (final (i, point) in [
        (2, bounds.bottomRight - const Offset(1, 1)),
        (0, bounds.topLeft + const Offset(1, 1)),
        (1, bounds.topCenter + const Offset(0, 1)),
      ]) {
        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(find.byType(SurgeSelectionLens), findsOneWidget);
        expect(tester.getSize(_thumb), const Size(100, 28));
        expect(
          tester.getCenter(_thumb),
          tester.getCenter(find.text(_labels[i])),
        );
      }
      await tester.tapAt(bounds.bottomCenter + const Offset(0, 2));
      await tester.dragFrom(bounds.center, const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(calls, [2, 0, 1]);
    },
  );

  testWidgets(
    'mode thumb halves contact shadow at every stop without changing film or geometry',
    (tester) async {
      for (final spec in [
        StaticThemeSpec.grayBlackLight,
        StaticThemeSpec.grayBlackDark,
      ]) {
        BoxDecoration? original;
        Color? film;
        for (final lighter in [false, true]) {
          await _pumpControl(
            tester,
            scheme: spec.colorScheme,
            palette: spec.colors,
            finish: DashboardControlFinish.glass,
            glass04: true,
            lightModeThumb: lighter,
          );
          await tester.pumpAndSettle();
          for (final (i, label) in _labels.indexed) {
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            final lens = tester.widget<SurgeSelectionLens>(
              find.byType(SurgeSelectionLens),
            );
            expect(lens.lightModeThumb, lighter);
            film ??= lens.film;
            expect(lens.film, film);
            final thumb =
                tester.widget<DecoratedBox>(_thumb).decoration as BoxDecoration;
            original ??= thumb;
            expect(thumb.gradient, original.gradient);
            expect(
              thumb.boxShadow!.single.color.a,
              original.boxShadow!.single.color.a * (lighter ? .5 : 1),
            );
            expect(
              tester.getRect(_thumb).left,
              tester.getRect(_control).left + 3 + i * 100,
            );
            expect(
              tester.getCenter(_thumb),
              tester.getCenter(find.text(label)),
            );
          }
        }
      }
    },
  );

  testWidgets(
    'only the glass thumb carries the lens across its original slots',
    (tester) async {
      final lens = find.byType(SurgeSelectionLens);
      for (final finish in DashboardControlFinish.values) {
        await _pumpControl(tester, finish: finish, glass04: false);
        expect(lens, findsNothing);
        if (finish != DashboardControlFinish.glass) {
          await _pumpControl(tester, finish: finish, glass04: true);
          expect(lens, findsNothing);
        }
      }
      for (final rtl in [false, true]) {
        final taps = <int>[];
        await _pumpControl(
          tester,
          finish: DashboardControlFinish.glass,
          glass04: true,
          direction: rtl ? TextDirection.rtl : TextDirection.ltr,
          onChanged: taps.add,
        );
        await tester.pumpAndSettle();
        expect(lens, findsOneWidget);
        expect(tester.getRect(lens), tester.getRect(_thumb));
        expect(tester.widget<SurgeSelectionLens>(lens).film.a, .76);
        expect(
          find.descendant(of: lens, matching: find.byType(Text)),
          findsNothing,
        );
        final start = tester.getRect(lens);
        await tester.tap(find.text('Global'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        final dx = tester.getRect(lens).left - start.left;
        expect(rtl ? -dx : dx, inExclusiveRange(0, 200));
        expect(tester.getRect(lens), tester.getRect(_thumb));
        await tester.pumpAndSettle();
        expect(tester.getCenter(lens), tester.getCenter(find.text('Global')));
        expect(taps, [2]);
      }
    },
  );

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
    testWidgets(
      '04 composes neutral plates and thumb on ${theme.preset} ${theme.brightness}',
      (tester) async {
        final alpha = SurgeGlass.controlTint(
          theme.brightness == Brightness.dark,
        );
        BoxDecoration? plate;
        CustomPainter? light;
        for (final track in [true, false]) {
          BoxDecoration? original;
          for (final enabled in [false, true]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: ThemeData(
                  colorScheme: theme.colorScheme,
                  extensions: [SurgeTheme.fromColors(theme.colors)],
                ),
                home: Center(
                  child: DashboardFrostedSurface(
                    base: theme.colors.fill,
                    track: track,
                    glass04: enabled,
                    radius: BorderRadius.circular(17),
                    child: const SizedBox(width: 311, height: 34),
                  ),
                ),
              ),
            );
            final surface = find.byType(DashboardFrostedSurface);
            final box = tester.widget<DecoratedBox>(
              find.descendant(of: surface, matching: find.byType(DecoratedBox)),
            );
            final decoration = box.decoration as BoxDecoration;
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.getSize(surface), const Size(311, 34));
            original ??= decoration;
            if (!enabled) continue;
            expect(decoration.border, original.border);
            expect(decoration.boxShadow, isNull);
            plate ??= decoration;
            expect(decoration, plate);
            final painter = tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: surface,
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!;
            light ??= painter;
            expect(painter.shouldRepaint(light), isFalse);
            for (final stop in decoration.gradient!.colors) {
              expect(stop.a, alpha);
              final background = Color.alphaBlend(stop, theme.colors.card);
              expect(background.r, closeTo(background.g, 1 / 255));
              expect(background.b, closeTo(background.g, 1 / 255));
              expect(
                (background.g - theme.colors.card.g).abs(),
                greaterThan(4 / 255),
              );
              final a = theme.colors.textSecondary.computeLuminance() + .05;
              final b = background.computeLuminance() + .05;
              expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
            }
          }
        }
        await _pumpControl(
          tester,
          scheme: theme.colorScheme,
          palette: theme.colors,
          finish: DashboardControlFinish.glass,
          glass04: true,
        );
        await tester.pumpAndSettle();
        final thumb =
            tester.widget<DecoratedBox>(_thumb).decoration as BoxDecoration;
        expect(tester.getSize(_thumb), const Size(100, 28));
        for (final stop in thumb.gradient!.colors) {
          expect(stop.r, closeTo(stop.g, 1 / 255));
          expect(stop.b, closeTo(stop.g, 1 / 255));
        }
        // Evaluate the middle of the thumb where the label sits, away
        // from the dark contact edge and the highlight at the top.
        final gradient = thumb.gradient!;
        final center = Color.lerp(
          gradient.colors[1],
          gradient.colors.last,
          (.5 - gradient.stops![1]) / (1 - gradient.stops![1]),
        )!;
        for (final track in plate!.gradient!.colors) {
          final bed = Color.alphaBlend(track, theme.colors.card);
          final selected = Color.alphaBlend(
            center,
            Color.alphaBlend(thumb.boxShadow!.single.color, bed),
          );
          expect(
            selected.computeLuminance(),
            greaterThan(bed.computeLuminance()),
          );
        }
      },
    );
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

  testWidgets(
    'HeroModeSegmentedControl keeps the solid mode thumb centered without SurgeSelectionLens or BackdropFilter',
    (tester) async {
      final textTheme = buildSlclashTextTheme();
      for (final spec in [
        StaticThemeSpec.grayBlackLight,
        StaticThemeSpec.grayBlackDark,
      ]) {
        for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
          var selected = Mode.rule;
          final taps = <Mode>[];
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                colorScheme: spec.colorScheme,
                textTheme: textTheme,
                extensions: [
                  SurgeTheme.fromColors(
                    spec.colors,
                    stateColors: spec.stateColors,
                  ),
                  SurgeTypography.fromTextTheme(textTheme),
                ],
              ),
              home: Directionality(
                textDirection: direction,
                child: Center(
                  child: SizedBox(
                    width: 306,
                    child: StatefulBuilder(
                      builder: (context, setState) => HeroModeSegmentedControl(
                        value: selected,
                        items: const [
                          SurgeSegmentedItem(value: Mode.rule, label: 'Rule'),
                          SurgeSegmentedItem(
                            value: Mode.direct,
                            label: 'Direct',
                          ),
                          SurgeSegmentedItem(
                            value: Mode.global,
                            label: 'Global',
                          ),
                        ],
                        onChanged: (mode) {
                          setState(() => selected = mode);
                          taps.add(mode);
                        },
                        hitHeight: 44,
                        trackHeight: 36,
                        outerRadius: 13,
                        thumbRadius: 10,
                        padding: const EdgeInsets.all(3),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          final control = find.byType(HeroModeSegmentedControl);
          final thumb = find
              .descendant(of: control, matching: find.byType(DecoratedBox))
              .last;
          expect(find.byType(SurgeSelectionLens), findsNothing);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.getSize(control), const Size(306, 44));
          expect(tester.getSize(thumb), const Size(100, 30));

          await tester.tap(find.text('Global'));
          await tester.pumpAndSettle();
          expect(taps, [Mode.global]);
          expect(
            tester.getCenter(thumb).dx,
            closeTo(tester.getCenter(find.text('Global')).dx, 0.5),
          );
          expect(
            tester.getCenter(thumb).dy,
            closeTo(tester.getCenter(find.text('Global')).dy, 0.5),
          );

          final thumbBox =
              tester.widget<DecoratedBox>(thumb).decoration as BoxDecoration;
          expect(
            thumbBox.color,
            spec.brightness == Brightness.dark ? const Color(0xFF3B3C3F) : Colors.white,
          );
          expect(thumbBox.boxShadow, isNull);
          expect(thumbBox.gradient, isNull);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
