import 'package:fl_clash/common/network_diagnostics_models.dart';
import 'package:fl_clash/common/network_diagnostics_store.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_latency_bar.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_probe_display.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_metrics.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_ring.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Status = NetworkDiagnosticLatencyStatus;

Widget _host({
  bool started = false,
  bool paused = false,
  bool reduceMotion = false,
  bool onlyProxy = true,
  double width = 384,
  double scale = 1,
  Traffic traffic = const Traffic(),
  bool timeout = false,
  bool pending = false,
  bool unavailable = false,
  bool refreshing = false,
  Locale locale = const Locale('zh', 'CN'),
  int latency = 1132,
  VoidCallback? onRetest,
}) {
  final scaler = TextScaler.linear(scale);
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: 850,
    textScaler: scaler,
  );
  final inset = OverviewStationRow.stationInset(layout);
  final text = buildSlclashTextTheme();
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      textTheme: text,
      extensions: [SurgeTheme.light(), SurgeTypography.fromTextTheme(text)],
    ),
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          textScaler: scaler,
          disableAnimations: reduceMotion,
        ),
        child: SizedBox(
          width: width,
          child: Center(
            child: SizedBox(
              width: layout.cardInnerWidth - 1 + 2 * inset,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: OverviewTrafficSection(
                      layout: layout,
                      connected: started && !paused,
                      onlyProxy: onlyProxy,
                      traffic: traffic,
                    ),
                  ),
                  OverviewStationRow(
                    layout: layout,
                    animate: !reduceMotion,
                    results: {
                      for (final target in NetworkDiagnosticTarget.all)
                        target.name: NetworkDiagnosticTargetState(
                          target: target,
                          latencyStatus: pending
                              ? _Status.refreshing
                              : unavailable
                              ? _Status.unavailable
                              : timeout
                              ? _Status.timeout
                              : refreshing
                              ? _Status.refreshing
                              : _Status.fresh,
                          refreshing: pending || refreshing,
                          latencyMs: pending ? null : latency + target.id.index,
                          countryCode: unavailable ? null : 'DE',
                        ),
                    },
                    onRetest: onRetest ?? () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final ring = find.byType(OverviewTrafficRing);
  final section = find.byType(OverviewStationRow);
  final bars = find.byType(OverviewLatencyBar);
  final buttons = find.descendant(
    of: find.byType(OverviewLatencyPreview),
    matching: find.byType(SurgePressable),
  );
  final note = find.text('仅统计代理');

  testWidgets(
    'narrow and enlarged traffic keeps scope and readable four-digit values',
    (tester) async {
      for (final width in [280.0, 320.0, 384.0]) {
        for (final scale in [if (width <= 320) 1.2, 1.3, 1.5, 2.0]) {
          await tester.pumpWidget(
            _host(
              width: width,
              scale: scale,
              traffic: const Traffic(up: 1073636966, down: 1125792532668416),
              reduceMotion: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(note, findsOneWidget);
          expect(ring, findsNothing);
          expect(bars, findsNothing);
          final metrics = find.byType(OverviewTrafficMetrics);
          if (width == 320 && scale == 1.2) {
            final heading = find.text('流量统计');
            final titleCenter =
                (tester.getTopLeft(heading).dy +
                    tester.getBottomLeft(note).dy) /
                2;
            expect(tester.getCenter(metrics).dy, closeTo(titleCenter, 1));
            expect(
              tester.getTopRight(heading).dx,
              lessThan(tester.getTopLeft(metrics).dx),
            );
          }
          expect(
            tester.getBottomLeft(metrics).dy,
            lessThan(tester.getTopLeft(section).dy),
          );
          for (var i = 0; i < 3; i++) {
            final value = find.byWidgetPredicate(
              (w) => w is Text && w.semanticsLabel == '${1132 + i}ms',
            );
            final cell = tester.getRect(buttons.at(i));
            expect(
              tester.getTopLeft(value).dx,
              greaterThanOrEqualTo(cell.left - .01),
            );
            expect(
              tester.getTopRight(value).dx,
              lessThanOrEqualTo(cell.right + .01),
            );
            expect(
              tester.getCenter(value).dy,
              greaterThan(tester.getCenter(find.byType(Image).at(i)).dy),
            );
          }
        }
      }
    },
  );

  testWidgets('idle note stays read-only and only the stations can retest', (
    tester,
  ) async {
    for (final (locale, action, onlyProxy, label) in [
      (const Locale('zh', 'CN'), '测试延迟', true, '仅统计代理'),
      (const Locale('zh', 'CN'), '测试延迟', false, '含直连流量'),
      (const Locale('en'), 'Test latency', true, 'Proxy traffic only'),
      (const Locale('en'), 'Test latency', false, 'Includes direct'),
    ]) {
      final scope = find.text(label);
      for (final (width, scale) in [
        (360.0, 1.0),
        (360.0, 1.15),
        (384.0, 1.0),
        (384.0, 1.15),
        (384.0, 1.2),
        (412.0, 1.0),
      ]) {
        var taps = 0;
        Widget build(bool busy) => _host(
          width: width,
          scale: scale,
          onlyProxy: onlyProxy,
          locale: locale,
          pending: busy,
          onRetest: () => taps++,
        );
        await tester.pumpWidget(build(false));
        await tester.pumpAndSettle();
        final origin = tester.getCenter(scope);
        final paragraph = tester.renderObject<RenderParagraph>(scope);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(tester.getSemantics(scope).label, label);
        if (locale.languageCode == 'zh') {
          final paintedWidth =
              tester.getTopRight(scope).dx - tester.getTopLeft(scope).dx;
          expect(paintedWidth / label.length, greaterThanOrEqualTo(12));
        }
        expect(
          tester
              .getSemantics(scope)
              .getSemanticsData()
              .flagsCollection
              .isButton,
          isFalse,
        );
        final layout = tester.widget<OverviewStationRow>(section).layout;
        expect(
          tester.getTopLeft(scope).dx,
          closeTo((width - layout.cardInnerWidth + 1) / 2, .01),
        );
        expect(find.bySemanticsLabel(action), findsOneWidget);
        final retry = find.byIcon(SurgeIcons.refresh);
        expect(retry, findsOneWidget);
        expect(find.byType(SurgePressable), findsNWidgets(4));
        await tester.tapAt(origin);
        expect(taps, 0);
        await tester.tap(retry);
        await tester.tap(buttons.first);
        expect(taps, 2);
        await tester.pumpWidget(build(true));
        await tester.pumpAndSettle();
        expect(tester.getCenter(scope), origin);
        await tester.tapAt(origin);
        await tester.tapAt(tester.getCenter(buttons.first));
        await tester.tapAt(tester.getCenter(retry));
        expect(taps, 2);
      }
    }
  });

  testWidgets('rapid reversals never shift the station or totals axes', (
    tester,
  ) async {
    for (final width in [320.0, 360.0, 384.0, 640.0]) {
      await tester.pumpWidget(_host(width: width));
      await tester.pumpAndSettle();
      final frame = tester.getRect(section);
      final totals = find.byType(OverviewTrafficMetrics);
      final bounds = tester.getRect(totals);
      for (final (started, paused) in [
        (true, false),
        (false, true),
        (true, false),
        (false, false),
      ]) {
        await tester.pumpWidget(
          _host(width: width, started: started, paused: paused),
        );
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 9));
          expect(tester.getRect(section), frame);
          expect(tester.getRect(totals), bounds);
          expect(
            tester.getCenter(buttons.at(1)).dx,
            closeTo(frame.center.dx, .01),
          );
          expect(buttons.hitTestable(), findsNWidgets(3));
          expect(note, findsOneWidget);
        }
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'visible idle clusters stay centered through refresh and timeout',
    (tester) async {
      for (final (width, fontScale) in [
        (360.0, 1.0),
        (360.0, 1.15),
        (384.0, 1.0),
        (384.0, 1.2),
        (412.0, 1.0),
        (640.0, 1.0),
      ]) {
        final scale = (width / 384).clamp(0.86, 1.07);
        List<Offset>? fresh;
        for (final (status, latency) in [
          (_Status.unavailable, 0),
          (_Status.refreshing, 0),
          (_Status.timeout, 0),
          (_Status.fresh, 1132),
          (_Status.refreshing, 1132),
          (_Status.fresh, 9),
          (_Status.fresh, 123456),
        ]) {
          final unavailable = status == _Status.unavailable;
          final pending = status == _Status.refreshing && latency == 0;
          final refreshing = status == _Status.refreshing && !pending;
          final timeout = status == _Status.timeout;
          await tester.pumpWidget(
            _host(
              width: width,
              scale: fontScale,
              unavailable: unavailable,
              pending: pending,
              refreshing: refreshing,
              timeout: timeout,
              latency: latency,
            ),
          );
          await tester.pumpAndSettle();
          expect(bars, findsNothing);
          expect(tester.takeException(), isNull);
          final anchors = <Offset>[];
          double? previousEnd;
          for (var i = 0; i < 3; i++) {
            final value = find.descendant(
              of: buttons.at(i),
              matching: pending || unavailable
                  ? find.byWidgetPredicate(
                      (w) =>
                          w is Semantics &&
                          w.properties.label == (pending ? '检测中' : '不可用'),
                    )
                  : timeout
                  ? find.text('超时')
                  : find.byWidgetPredicate(
                      (w) =>
                          w is Text && w.semanticsLabel == '${latency + i}ms',
                    ),
            );
            final cell = tester.getRect(buttons.at(i));
            final logo = find.byType(Image).at(i);
            final route = unavailable
                ? find.byIcon(SurgeIcons.network).at(i)
                : find.text('🇩🇪').at(i);
            // Measure the transformed PNG's opaque bounds and the fitted
            // readout, not the enclosing Row or the tap partition.
            final left = tester.getTopLeft(logo).dx;
            final imageWidth = tester.getTopRight(logo).dx - left;
            final start = left + imageWidth * (i == 0 ? .09 : .08);
            final end = tester.getTopRight(value).dx;
            if (fontScale > 1.15 && previousEnd != null) {
              expect(start - previousEnd, greaterThanOrEqualTo(7.99));
            }
            previousEnd = end;
            final center = (start + end) / 2;
            expect(center, closeTo(cell.center.dx, .15));
            expect(
              center,
              closeTo(tester.getCenter(section).dx + (i - 1) * cell.width, .15),
            );
            expect(start, greaterThanOrEqualTo(cell.left - .01));
            expect(end, lessThanOrEqualTo(cell.right + .01));
            expect(
              tester.getCenter(route).dx,
              inExclusiveRange(start, tester.getTopLeft(value).dx),
            );
            anchors.addAll([
              tester.getCenter(logo),
              tester.getCenter(route),
              Offset(tester.getTopLeft(value).dx, 0),
            ]);
            expect(
              tester.getRect(section).bottom -
                  tester.getRect(buttons.at(i)).bottom,
              closeTo(0, 0.01),
            );
            expect(
              tester.getSize(buttons.at(i)).height,
              closeTo((32 * scale).clamp(32, double.infinity), 0.01),
            );
          }
          if (status == _Status.fresh) fresh = anchors;
          if (refreshing) expect(anchors, fresh);
        }
      }
    },
  );

  testWidgets('large idle stations accept a single tap at either edge', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(scale: 1.2, latency: 1234, onRetest: () => taps++),
    );
    await tester.pumpAndSettle();
    final first = tester.getRect(find.byType(Image).first);
    final last = tester.getRect(
      find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == '1236ms'),
    );
    final edges = [
      first.centerLeft + Offset(first.width * .1, 0),
      last.centerRight - const Offset(1, 0),
      tester.getRect(buttons.first).centerLeft + const Offset(1, 0),
      tester.getRect(buttons.last).centerRight - const Offset(1, 0),
    ];
    for (final (index, point) in edges.indexed) {
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(taps, index + 1);
    }
  });

  testWidgets('short idle content retains the entire retest partition', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(_host(unavailable: true, onRetest: () => taps++));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      final cell = tester.getRect(buttons.at(i));
      await tester.tapAt(cell.topLeft + const Offset(1, 1));
      await tester.tapAt(cell.bottomRight - const Offset(1, 1));
      expect(taps, (i + 1) * 2);
    }
    await tester.pumpAndSettle();
  });

  testWidgets(
    'pause retains totals and all three routes stay readable and tappable',
    (tester) async {
      var taps = 0;
      const totals = Traffic(up: 123, down: 456);
      for (final (started, paused) in [
        (false, false),
        (true, false),
        (false, true),
      ]) {
        await tester.pumpWidget(
          _host(
            started: started,
            paused: paused,
            reduceMotion: paused,
            traffic: totals,
            onRetest: () => taps++,
          ),
        );
        await tester.pumpAndSettle();
        final metrics = tester.widget<OverviewTrafficMetrics>(
          find.byType(OverviewTrafficMetrics),
        );
        expect(metrics.connected, started && !paused);
        expect(metrics.traffic, totals);
        expect(ring, findsNothing);
        expect(find.text('🇩🇪'), findsNWidgets(3));
        expect(bars, findsNothing);
        expect(buttons, findsNWidgets(3));
        for (var i = 0; i < 3; i++) {
          expect(
            tester.getSize(buttons.at(i)).width,
            closeTo(tester.getSize(section).width / 3, .01),
          );
          expect(tester.getSize(buttons.at(i)).height, 32);
          expect(
            find.bySemanticsLabel(RegExp('${1132 + i}ms')),
            findsOneWidget,
          );
          final before = taps;
          await tester.tap(buttons.at(i));
          await tester.pump();
          expect(taps, before + 1);
        }
      }
      await tester.pumpAndSettle();
    },
  );

  testWidgets('fallback and Chinese timeout maintain row geometry', (
    tester,
  ) async {
    for (final width in [300.0, 320.0, 360.0, 384.0, 412.0]) {
      for (final scale in [1.0, 1.2, 1.3, 2.0]) {
        await tester.pumpWidget(
          _host(width: width, scale: scale, timeout: true, reduceMotion: true),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(bars, findsNothing);
        expect(find.text('超时'), findsNWidgets(3));
        if (scale == 1 && width == 384) {
          expect(
            tester.getCenter(find.text('超时').first).dy,
            closeTo(tester.getCenter(find.byType(Image).first).dy - 0.75, 0.01),
          );
        }
      }
    }
  });

  test('late route callbacks and retained timeout values cannot reappear', () {
    final display = OverviewProbeDisplay();
    final store = NetworkDiagnosticsStore();
    final oldPath = display.path;
    const name = 'GitHub';
    void commit(int? ms) {
      store.commitLatency(
        target: name,
        generation: store.generation,
        latencyMs: ms,
        measuredAt: DateTime(2026),
      );
      display.update(display.path, store.states);
    }

    void refresh() {
      store.beginRefresh(routeChange: true);
      display.update(display.path, store.states);
    }

    refresh();
    commit(99);
    store.commitRoute(
      target: name,
      generation: store.generation,
      countryCode: 'JP',
      countrySource: NetworkDiagnosticCountrySource.coreTracker,
      countryConfidence: NetworkDiagnosticConfidence.high,
      measuredAt: DateTime(2026),
    );
    store.finishTarget(
      target: name,
      generation: store.generation,
      routeChange: true,
      gotRoute: true,
    );
    display.update(display.path, store.states);
    refresh();
    expect(display.results[name]!.latencyMs, 99);
    expect(display.results[name]!.countryCode, 'JP');
    display.invalidate();
    display.update(oldPath, store.states);
    expect(display.results, isEmpty);
    refresh();
    expect(display.results[name]!.latencyMs, isNull);
    expect(display.results[name]!.countryCode, isNull);
    commit(1234);
    expect(display.results[name]!.latencyMs, 1234);
    expect(display.results[name]!.countryCode, isNull);
    refresh();
    commit(null);
    expect(display.results[name]!.latencyStatus, _Status.timeout);
    refresh();
    expect(store.states[name]!.latencyMs, 1234);
    expect(display.results[name]!.latencyMs, isNull);
  });
}
