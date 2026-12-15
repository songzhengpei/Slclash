import 'dart:ui' show Tristate;

import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/widgets/surge/dashboard_control_finish.dart';
import 'package:fl_clash/widgets/surge/dashboard_frosted_surface.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

const _group = 'Final · 自动选择 · 长策略组名称';
const _node = 'Edge 01 · Hong Kong · Premium';

Widget _host({
  bool glass04 = SurgeGlass.enabled,
  DashboardControlFinish? finish,
  StaticThemeSpec? theme,
  double width = 300,
  String group = _group,
  String node = _node,
  TextDirection direction = TextDirection.ltr,
  VoidCallback? onGroup,
  VoidCallback? onNode,
}) {
  return MaterialApp(
    theme: theme == null
        ? null
        : ThemeData(
            colorScheme: theme.colorScheme,
            extensions: [SurgeTheme.fromColors(theme.colors)],
          ),
    home: Scaffold(
      body: Directionality(
        textDirection: direction,
        child: Center(
          child: SizedBox(
            width: width,
            child: SurgeDualSelectBar(
              dashboardStyle: true,
              glass04: glass04,
              finish: finish,
              firstLabel: group,
              secondLabel: node,
              firstSemanticLabel: '策略组',
              secondSemanticLabel: '节点',
              onFirstTap: onGroup,
              onSecondTap: onNode,
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              radius: 22,
              itemRadius: 18,
              dividerHeight: 16,
              dividerMargin: 10,
              iconSize: 16,
              labelGap: 2,
              itemVerticalInset: 3,
              labelStyle: const TextStyle(fontSize: 14),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final fields = find.byType(SurgePressable);
  final arrows = find.byIcon(SurgeIcons.expand);

  for (final finish in DashboardControlFinish.values) {
    group(finish.name, () {
      testWidgets('full-height targets flank a short inert divider', (
        tester,
      ) async {
        final taps = <String>[];
        await tester.pumpWidget(
          _host(
            finish: finish,
            onGroup: () => taps.add('group'),
            onNode: () => taps.add('node'),
          ),
        );

        final bar = tester.getRect(find.byType(SurgeDualSelectBar));
        expect(bar.size, const Size(300, 34));
        expect(fields, findsNWidgets(2));
        final divider = tester.getRect(
          find.descendant(
            of: find.byType(SurgeDualSelectBar),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Container && widget.constraints?.maxWidth == 0.75,
            ),
          ),
        );
        expect(divider.size, const Size(0.75, 14));
        expect(divider.center, bar.center);
        expect(
          tester.getRect(fields.first),
          Rect.fromLTRB(bar.left, bar.top, divider.left, bar.bottom),
        );
        expect(
          tester.getRect(fields.last),
          Rect.fromLTRB(divider.right, bar.top, bar.right, bar.bottom),
        );
        for (final field in tester.widgetList<SurgePressable>(fields)) {
          expect(field.compact, isTrue);
          expect(field.scaleFeedback, isFalse);
          expect(field.overlayOpacity, 0.06);
        }
        for (final target in [fields.first, fields.last]) {
          final bounds = tester.getRect(target).deflate(1);
          await tester.tapAt(bounds.topLeft);
          await tester.tapAt(bounds.bottomRight);
          await tester.tapAt(bounds.centerLeft);
          await tester.tapAt(bounds.centerRight);
        }
        await tester.tapAt(bar.center);
        expect(taps, [...List.filled(4, 'group'), ...List.filled(4, 'node')]);
      });

      for (final direction in TextDirection.values) {
        testWidgets('short labels and arrows center together in $direction', (
          tester,
        ) async {
          await tester.pumpWidget(
            _host(
              finish: finish,
              group: 'Final',
              node: 'Edge 01',
              direction: direction,
              onGroup: () {},
              onNode: () {},
            ),
          );
          for (final (index, label) in ['Final', 'Edge 01'].indexed) {
            final field = tester.getRect(fields.at(index));
            final text = tester.getRect(find.text(label));
            final arrow = tester.getRect(arrows.at(index));
            expect(arrow.size, const Size.square(16));
            expect(text.expandToInclude(arrow).center, field.center);
            expect(
              direction == TextDirection.rtl
                  ? text.left - arrow.right
                  : arrow.left - text.right,
              3,
            );
          }
        });

        testWidgets('narrow fields keep trailing arrows in $direction', (
          tester,
        ) async {
          await tester.pumpWidget(
            _host(finish: finish, width: 204, direction: direction),
          );
          expect(tester.takeException(), isNull);
          final rtl = direction == TextDirection.rtl;
          expect(
            tester.getCenter(fields.first).dx >
                tester.getCenter(fields.last).dx,
            rtl,
          );
          for (final (index, label) in [_group, _node].indexed) {
            final field = tester.getRect(fields.at(index));
            final arrow = tester.getRect(arrows.at(index));
            final text = tester.getRect(find.text(label));
            expect(rtl ? field.right - text.right : text.left - field.left, 12);
            expect(
              rtl ? arrow.left - field.left : field.right - arrow.right,
              12,
            );
            final widget = tester.widget<Text>(find.text(label));
            expect(widget.maxLines, 1);
            expect(widget.style!.fontSize, 14);
            expect(widget.overflow, TextOverflow.ellipsis);
          }
        });
      }

      testWidgets(
        'fields announce full values once and expose only available actions',
        (tester) async {
          var taps = 0;
          await tester.pumpWidget(
            _host(finish: finish, width: 204, onGroup: () => taps++),
          );
          final group = tester
              .getSemantics(find.bySemanticsLabel('策略组'))
              .getSemanticsData();
          final node = tester
              .getSemantics(find.bySemanticsLabel('节点'))
              .getSemanticsData();
          expect(group.value, _group);
          expect(node.value, _node);
          expect(group.flagsCollection.isButton, isTrue);
          expect(node.flagsCollection.isButton, isTrue);
          expect(group.flagsCollection.isEnabled, Tristate.isTrue);
          expect(node.flagsCollection.isEnabled, Tristate.isFalse);
          expect(group.hasAction(SemanticsAction.tap), isTrue);
          expect(node.hasAction(SemanticsAction.tap), isFalse);
          expect(
            tester.widget<Icon>(arrows.last).color!.a,
            lessThan(tester.widget<Icon>(arrows.first).color!.a),
          );
          await tester.tapAt(tester.getCenter(fields.last));
          expect(taps, 0);
          await tester.tap(fields.first);
          expect(taps, 1);
        },
      );
    });
  }

  for (final theme in StaticThemeSpec.values) {
    testWidgets(
      'shared surface and contrast in ${theme.preset} ${theme.brightness}',
      (tester) async {
        BoxDecoration? satin;
        for (final (finish, glass04) in [
          (DashboardControlFinish.satin, false),
          (DashboardControlFinish.glass, false),
          (DashboardControlFinish.satin, true),
          (DashboardControlFinish.glass, true),
        ]) {
          await tester.pumpWidget(
            _host(
              finish: finish,
              glass04: glass04,
              theme: theme,
              onGroup: () {},
              onNode: () {},
            ),
          );
          final surface = find.descendant(
            of: find.byType(SurgeDualSelectBar),
            matching: find.byType(DecoratedBox),
          );
          expect(surface, findsOneWidget);
          expect(
            tester.getRect(surface),
            tester.getRect(find.byType(SurgeDualSelectBar)),
          );
          final decoration =
              tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;
          satin ??= decoration;
          if (glass04 && finish == DashboardControlFinish.glass) {
            final plate = tester.widget<DashboardFrostedSurface>(
              find.byType(DashboardFrostedSurface),
            );
            expect(plate.base, theme.colors.fill);
            expect(plate.glass04, isTrue);
            final tint = SurgeGlass.controlTint(
              theme.brightness == Brightness.dark,
            );
            for (final stop in decoration.gradient!.colors) {
              expect(stop.a, tint);
              final color = Color.alphaBlend(stop, theme.colors.card);
              expect(color.r, closeTo(color.g, 1 / 255));
              expect(color.b, closeTo(color.g, 1 / 255));
            }
            expect(decoration.boxShadow, isNull);
            expect(find.byType(BackdropFilter), findsNothing);
          } else {
            expect(decoration, satin);
            expect(decoration.boxShadow, hasLength(1));
            expect(
              decoration.gradient!.colors.first.computeLuminance(),
              greaterThan(decoration.gradient!.colors.last.computeLuminance()),
            );
          }
          expect(decoration.border, isNotNull);
          final colors = decoration.gradient!.colors;
          for (final color in colors) {
            expect(color.a, lessThan(1));
            final background = Color.alphaBlend(color, theme.colors.card);
            final a = background.computeLuminance() + .05;
            for (final foreground in [
              tester.widget<Text>(find.text(_group)).style!.color!,
              tester.widget<Text>(find.text(_node)).style!.color!,
              tester.widget<Icon>(arrows.first).color!,
            ]) {
              final b = foreground.computeLuminance() + .05;
              expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
            }
          }
        }
      },
    );
  }
}
