import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_chart_lab.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_chart.dart';
import 'package:fl_clash/widgets/line_chart.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('history keeps every tick including repeats and isolated peaks', () {
    final history = OverviewTrafficHistory()..syncSession(DateTime(2026), 1);
    addTearDown(history.dispose);
    var notifications = 0;
    history.addListener(() => notifications++);
    const steady = Traffic(up: 100);
    const peak = Traffic(down: 60000);
    for (var i = 0; i < 60; i++) {
      history.append(history.generation, i == 1 ? peak : steady);
    }
    final firstWindow = history.value;
    expect(firstWindow, [steady, peak, ...List.filled(58, steady)]);
    history.append(history.generation, steady);
    expect(history.value.length, 60);
    expect(history.value.first, peak);
    expect(firstWindow.first, steady);
    history.append(history.generation, steady);
    expect(history.value, List.filled(60, steady));
    history.append(history.generation, steady);
    expect(notifications, 63);
  });

  test('pause, stop and session changes reject in-flight samples', () {
    final history = OverviewTrafficHistory();
    addTearDown(history.dispose);
    final started = DateTime(2026);
    const speed = Traffic(up: 5000, down: 13000);
    history.append(history.generation, speed);
    expect(history.value, isEmpty);
    history.syncSession(started, 1);
    final initial = history.generation;
    history.append(initial, speed);
    history.syncSession(started, 1);
    expect(history.value, [speed]);
    history.syncSession(null, 1);
    expect(history.value, isEmpty);
    history.syncSession(started, 1);
    history.append(initial, speed);
    expect(history.value, isEmpty);
    history.append(history.generation, speed);
    expect(history.value, [speed]);
    final resumed = history.generation;
    history.syncSession(started, 2);
    history.append(resumed, speed);
    expect(history.value, isEmpty);
    history.append(history.generation, speed);
    history.syncSession(started.add(const Duration(seconds: 1)), 2);
    expect(history.value, isEmpty);
    history.append(history.generation, speed);
    history.syncSession(null, null);
    expect(history.value, isEmpty);
  });

  testWidgets('outside profile the card retains its two original charts', (
    tester,
  ) async {
    expect(overviewChartEnabled, isFalse);
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 384,
      viewportHeight: DashboardResponsiveLayout.referenceViewportHeight,
      textScaler: TextScaler.noScaling,
    );
    final text = buildSlclashTextTheme();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          uiAutoRefreshEnabledProvider.overrideWithValue(false),
          appForegroundProvider.overrideWithValue(true),
          currentPageLabelProvider.overrideWithValue(PageLabel.dashboard),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          theme: ThemeData(
            textTheme: text,
            extensions: [
              SurgeTheme.light(),
              SurgeTypography.fromTextTheme(text),
            ],
          ),
          home: Scaffold(
            body: SizedBox(
              width: layout.viewportWidth,
              child: SurgeNetworkOverviewCard(layout: layout),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final charts = find.byType(LineChart);
    expect(charts, findsNWidgets(2));
    expect(find.byType(OverviewChartLab), findsNothing);
    expect(find.byType(OverviewTrafficChart), findsNothing);
    expect(tester.getRect(charts.first), tester.getRect(charts.last));
    expect(
      tester.getSize(charts.first).height,
      NetworkOverviewCardLayoutCalculator.chartHeightFor(layout),
    );
    await tester.longPressAt(tester.getCenter(charts.last));
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
  });

  testWidgets('long press selects a style without changing chart bounds', (
    tester,
  ) async {
    Widget host() => MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const Text('Header'),
            SizedBox(
              height: 82,
              child: OverviewChartLab(
                builder: (style) => Center(child: Text(style.name)),
              ),
            ),
            const Text('Totals'),
          ],
        ),
      ),
    );
    await tester.pumpWidget(host());
    final chart = find.byType(OverviewChartLab);
    final bounds = tester.getRect(chart);
    final totals = tester.getRect(find.text('Totals'));
    expect(bounds.height, 82);
    expect(find.text('filled'), findsOneWidget);
    await tester.longPress(find.text('Header'));
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsNothing);
    Future<void> open(String selected) async {
      await tester.longPressAt(bounds.topLeft + const Offset(10, 10));
      await tester.pumpAndSettle();
      final tiles = tester.widgetList<ListTile>(find.byType(ListTile));
      expect(tiles.length, 3);
      final active = tiles.singleWhere((tile) => tile.selected);
      expect((active.title! as Text).data, selected);
      expect(find.byIcon(SurgeIcons.confirm), findsOneWidget);
    }

    await open('03 轻填充');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    for (final (current, next) in [
      (OverviewChartStyle.filled, OverviewChartStyle.original),
      (OverviewChartStyle.original, OverviewChartStyle.line),
      (OverviewChartStyle.line, OverviewChartStyle.filled),
    ]) {
      await open(current.label);
      await tester.tap(find.text(next.label));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);
      expect(find.text(next.name), findsOneWidget);
      expect(tester.getRect(chart), bounds);
      expect(tester.getRect(find.text('Totals')), totals);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(host());
      expect(find.text(next.name), findsOneWidget);
    }
  });
}
