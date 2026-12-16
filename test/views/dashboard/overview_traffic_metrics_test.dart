import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_metrics.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required Traffic traffic,
  double width = 384,
  double scale = 1,
  bool connected = true,
  double? ring,
  ColorScheme? scheme,
}) {
  final colors = scheme ?? StaticThemeSpec.grayBlackLight.colorScheme;
  final surge = SurgeTheme.fromColorScheme(colors);
  final text = buildSlclashTextTheme();
  final scaler = TextScaler.linear(scale);
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: DashboardResponsiveLayout.referenceViewportHeight,
    textScaler: scaler,
  );
  Widget metrics(bool rate) => OverviewTrafficMetrics(
    traffic: traffic,
    layout: layout,
    connected: connected,
    rate: rate,
  );
  return MaterialApp(
    theme: ThemeData(
      colorScheme: colors,
      textTheme: text,
      extensions: [surge, SurgeTypography.fromTextTheme(text)],
    ),
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(textScaler: scaler),
        child: ring != null
            ? SizedBox.square(
                dimension: ring,
                child: OverviewRingReadout(traffic: traffic, layout: layout),
              )
            : SizedBox(
                width: layout.cardInnerWidth - 2 * surge.spacing.hairline,
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (!layout.requiresReflow) ...[
                          SizedBox(
                            width: layout.textIcon(18) + layout.geometry(8),
                          ),
                          Expanded(
                            child: Text('网络概览', style: text.titleMedium),
                          ),
                          SizedBox(width: layout.geometry(12)),
                        ] else
                          const Spacer(),
                        metrics(true),
                      ],
                    ),
                    Row(
                      children: [
                        if (!layout.requiresReflow)
                          SizedBox(width: layout.geometry(112)),
                        const Spacer(),
                        metrics(false),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    ),
  );
}

Rect _painted(WidgetTester tester, Finder target) {
  final box = tester.renderObject<RenderBox>(target);
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

void main() {
  testWidgets(
    'rates and totals align right without sacrificing formatted digits',
    (tester) async {
      for (final width in [280.0, 320.0, 360.0, 384.0, 412.0, 640.0]) {
        for (final scale in [1.0, 1.3, 1.6, 2.0]) {
          List<double>? before;
          for (final traffic in const [
            Traffic(up: 4301, down: 1073636966),
            Traffic(up: 0, down: 1),
            Traffic(up: 1073636966, down: 1073741824),
            Traffic(up: 1125792532668416, down: 9876543210987654),
          ]) {
            await tester.pumpWidget(
              _host(traffic: traffic, width: width, scale: scale),
            );
            expect(
              tester.takeException(),
              isNull,
              reason: 'width $width, scale $scale',
            );
            final rows = find.byType(OverviewTrafficMetrics);
            final ends = <double>[];
            for (var i = 0; i < 2; i++) {
              final row = rows.at(i);
              final rect = tester.getRect(row);
              final metrics = tester.widget<OverviewTrafficMetrics>(row);
              final labels = find.descendant(
                of: row,
                matching: find.byType(Text),
              );
              final icons = find.descendant(
                of: row,
                matching: find.bySubtype<Icon>(),
              );
              final up = _painted(tester, labels.first);
              final down = _painted(tester, labels.last);
              final first = _painted(tester, icons.first);
              final second = _painted(tester, icons.last);
              final gap = metrics.layout.geometry(8);
              expect(first.left, greaterThanOrEqualTo(rect.left - .01));
              expect(up.right, closeTo(rect.center.dx - gap / 2, .01));
              expect(second.left - up.right, greaterThanOrEqualTo(gap - .01));
              expect(down.right, closeTo(rect.right, .01));
              final spacing =
                  metrics.layout.geometry(3) / metrics.layout.textIcon(14);
              expect(
                up.left - first.right,
                closeTo(first.width * spacing, .01),
              );
              expect(
                down.left - second.right,
                closeTo(second.width * spacing, .01),
              );
              if (width == 384 && scale == 1) {
                expect(down.right - up.right, closeTo(100, .01));
              }
              ends.addAll([up.right, down.right]);
            }
            expect(ends[0], closeTo(ends[2], .01));
            expect(ends[1], closeTo(ends[3], .01));
            if (before != null) {
              for (var i = 0; i < ends.length; i++) {
                expect(ends[i], closeTo(before[i], .01));
              }
            }
            before = ends;
            for (final value in [traffic.up, traffic.down]) {
              for (final suffix in ['/s', '']) {
                final label = '${value.traffic.show}$suffix';
                final target = find.bySemanticsLabel(label);
                expect(target, findsOneWidget);
                expect(tester.getSemantics(target).label, label);
              }
            }
          }
        }
      }
    },
  );

  testWidgets('a carry in one direction never moves the adjacent group', (
    tester,
  ) async {
    List<Rect>? prior;
    for (final up in [0, 1023, 1024, 1073636966, 1073741824]) {
      await tester.pumpWidget(_host(traffic: Traffic(up: up, down: 12345)));
      final positions = [
        for (var i = 0; i < 2; i++)
          _painted(tester, find.byIcon(SurgeIcons.arrowDown).at(i)),
      ];
      if (prior != null) expect(positions, prior);
      prior = positions;
    }
  });

  testWidgets('two exact readouts fit within the ring opening', (tester) async {
    for (final diameter in [72.0, 82.0, 84.0]) {
      for (final scale in [1.0, 1.6, 2.0]) {
        for (final traffic in const [
          Traffic(),
          Traffic(up: 1073636966, down: 9876543210987654),
        ]) {
          await tester.pumpWidget(
            _host(
              traffic: traffic,
              width: diameter == 72 ? 280 : 384,
              scale: scale,
              ring: diameter,
            ),
          );
          expect(tester.takeException(), isNull);
          final center = tester.getCenter(find.byType(OverviewRingReadout));
          for (final (index, value) in [traffic.up, traffic.down].indexed) {
            final label = find.byType(Text).at(index);
            expect(
              tester.widget<Text>(label).semanticsLabel,
              value.traffic.show,
            );
            final arrow = find.byIcon(
              index == 0 ? SurgeIcons.arrowUp : SurgeIcons.arrowDown,
            );
            final bounds = _painted(
              tester,
              label,
            ).expandToInclude(_painted(tester, arrow));
            expect(bounds.center.dx, closeTo(center.dx, .01));
            expect(
              index == 0
                  ? bounds.bottom <= center.dy + .01
                  : bounds.top >= center.dy - .01,
              isTrue,
            );
            for (final corner in [
              bounds.topLeft,
              bounds.topRight,
              bounds.bottomLeft,
              bounds.bottomRight,
            ]) {
              expect((corner - center).distance, lessThan(diameter / 2 - 8.8));
            }
          }
        }
      }
    }
  });

  testWidgets('numbers and units retain contrast against card gradients', (
    tester,
  ) async {
    for (final scheme in [
      for (final spec in StaticThemeSpec.values) spec.colorScheme,
      for (final variant in dynamicColorSchemeVariants)
        for (final brightness in Brightness.values)
          ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: brightness,
            dynamicSchemeVariant: variant,
          ),
    ]) {
      final card = DashboardSurface.cardDecoration(
        surge: SurgeTheme.fromColorScheme(scheme),
        brightness: scheme.brightness,
        borderRadius: BorderRadius.zero,
        variant: DashboardSurfaceVariant.matte,
      );
      for (final connected in [true, false]) {
        await tester.pumpWidget(
          _host(
            traffic: const Traffic(up: 4301, down: 8192),
            scheme: scheme,
            connected: connected,
          ),
        );
        await tester.pumpAndSettle();
        final texts = tester.widgetList<Text>(
          find.descendant(
            of: find.byType(OverviewTrafficMetrics),
            matching: find.byType(Text),
          ),
        );
        expect(texts.length, 4);
        for (final text in texts) {
          final style = text.style!;
          expect(
            style.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(style.fontSize, 15);
          expect(style.fontWeight, FontWeight.w600);
          final spans = (text.textSpan! as TextSpan).children!;
          expect(((spans.first as WidgetSpan).child as SizedBox).width, 1.5);
          final unit = spans.last.style!;
          expect(unit.fontSize, 12);
          expect(unit.fontWeight, FontWeight.w500);
          expect(unit.color, isNull);
          expect(style.color!.a, 1);
          final ink = style.color!.computeLuminance() + 0.05;
          for (final color in card.gradient!.colors) {
            final surface = color.computeLuminance() + 0.05;
            expect(
              ink > surface ? ink / surface : surface / ink,
              greaterThanOrEqualTo(4.5),
            );
          }
        }
      }
    }
  });
}
