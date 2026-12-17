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
  bool animateTotal = true,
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
  final card = NetworkOverviewCardLayoutCalculator.layoutFor(
    availableOuterHeight: 0,
    responsiveLayout: layout,
    contentExpansionFraction: 0,
  );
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
              width:
                  layout.cardInnerWidth -
                  1 +
                  2 * OverviewTrafficSection.stationInset(layout),
              child: OverviewTrafficSection(
                started: started,
                paused: paused,
                animate: true,
                animateTotal: animateTotal,
                onlyProxy: onlyProxy,
                layout: layout,
                cardLayout: card,
                traffic: traffic,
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
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final ring = find.byType(OverviewTrafficRing);
  final section = find.byType(OverviewTrafficSection);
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
        for (final scale in [1.3, 1.5, 2.0]) {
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
          expect(ring, findsOneWidget);
          expect(bars, findsNWidgets(3));
          final meter = find.byType(OverviewTrafficMetrics);
          expect(
            tester.getTopLeft(meter).dx,
            greaterThan(tester.getTopRight(ring).dx),
          );
          expect(
            tester.getTopLeft(bars.first).dy,
            greaterThan(tester.getBottomLeft(meter).dy),
          );
          expect(
            tester.getSize(find.byType(OverviewLatencyPreview)).width,
            tester.getSize(section).width,
          );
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
        final icon = tester.getCenter(find.byIcon(SurgeIcons.traffic));
        expect(origin.dy, closeTo(icon.dy, 0.01));
        // The note remains aligned to the card content, even when the
        // station hit regions extend farther into the card padding.
        final layout = tester.widget<OverviewTrafficSection>(section).layout;
        expect(
          tester.getTopRight(scope).dx,
          closeTo((width + layout.cardInnerWidth - 1) / 2, 0.01),
        );
        expect(
          tester.getTopLeft(scope).dx,
          greaterThanOrEqualTo(tester.getTopRight(ring).dx + 3.7),
        );
        expect(find.semantics.byLabel(action), findsNothing);
        expect(find.byIcon(SurgeIcons.refresh), findsNothing);
        expect(find.byType(SurgePressable), findsNWidgets(3));
        await tester.tapAt(origin);
        expect(taps, 0);
        await tester.tap(buttons.first);
        expect(taps, 1);
        await tester.pumpWidget(build(true));
        await tester.pumpAndSettle();
        expect(tester.getCenter(scope), origin);
        expect(find.semantics.byLabel(action), findsNothing);
        await tester.tapAt(origin);
        await tester.tapAt(tester.getCenter(buttons.first));
        expect(taps, 1);
      }
    }
  });

  testWidgets('resumed totals skip only the ring reveal', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    final startX = tester.getCenter(ring).dx;
    await tester.pumpWidget(
      _host(
        started: true,
        animateTotal: false,
        traffic: const Traffic(up: 10, down: 90),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getCenter(ring).dx, inExclusiveRange(82, startX));
    expect(tester.widget<OverviewTrafficRing>(ring).animate, isFalse);
    await tester.pumpAndSettle();
    expect(note, findsNothing);
    await tester.pumpWidget(
      _host(started: true, traffic: const Traffic(up: 30, down: 100)),
    );
    expect(tester.widget<OverviewTrafficRing>(ring).animate, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('station fades stay clear of the ring during reversals', (
    tester,
  ) async {
    for (final width in [360.0, 384.0, 640.0]) {
      await tester.pumpWidget(_host(width: width));
      await tester.pumpAndSettle();
      final frame = tester.getRect(section);
      final scale = (width / 384).clamp(0.86, 1.07);
      var hidden = 0;
      var fading = 0;
      for (final (started, frames) in [
        (true, 32),
        (false, 16),
        (true, 13),
        (false, 32),
      ]) {
        await tester.pumpWidget(_host(width: width, started: started));
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(milliseconds: 9));
          expect(tester.getRect(section), frame);
          final bounds = tester.getRect(ring);
          if (note.evaluate().isNotEmpty) {
            expect(tester.getTopLeft(note).dx, greaterThan(bounds.right));
          }
          final preview = find.byType(OverviewLatencyPreview);
          final opacity = tester
              .widget<Opacity>(
                find.ancestor(of: preview, matching: find.byType(Opacity)),
              )
              .opacity;
          final t = (84 - bounds.width / scale) / 2;
          if (t > 0.43 && t < 0.5) expect(opacity, 0);
          if (opacity == 0) {
            hidden++;
            expect(buttons.hitTestable(), findsNothing);
            expect(find.semantics.byLabel(RegExp('1132ms')), findsNothing);
            continue;
          }
          if (opacity < 1) fading++;
          if (tester.widget<OverviewLatencyPreview>(preview).horizontal) {
            final iconsTop = tester.getBottomLeft(preview).dy - 25 * scale;
            expect(
              iconsTop - bounds.bottom,
              greaterThanOrEqualTo(2 * scale - 0.01),
            );
          } else {
            expect(
              tester.getTopLeft(preview).dx - bounds.right,
              greaterThanOrEqualTo(4 * scale - 0.01),
            );
          }
        }
      }
      expect(hidden, greaterThan(0));
      expect(fading, greaterThan(0));
      expect(buttons.hitTestable(), findsNWidgets(3));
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
              closeTo(tester.getCenter(ring).dx + (i - 1) * cell.width, .15),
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
              closeTo(11 * scale, 0.01),
            );
            expect(
              tester.getSize(buttons.at(i)).height,
              closeTo(32 * scale, 0.01),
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
    'one ring moves between compact direct and confirmed active layouts',
    (tester) async {
      var taps = 0;
      const totals = Traffic(up: 123, down: 456);
      await tester.pumpWidget(_host(traffic: totals, onRetest: () => taps++));
      await tester.pumpAndSettle();
      final frame = tester.getRect(section);
      final element = tester.element(ring);
      expect(tester.getCenter(ring).dx, closeTo(192, 0.01));
      expect(tester.getCenter(ring).dy - frame.top, closeTo(64, 0.01));
      expect(tester.getSize(ring), const Size.square(84));
      expect(
        tester
            .widget<OverviewRingReadout>(find.byType(OverviewRingReadout))
            .traffic,
        totals,
      );
      expect(find.byType(OverviewTrafficMetrics), findsNothing);
      expect(find.text('🇩🇪'), findsNWidgets(3));
      expect(bars, findsNothing);
      expect(buttons, findsNWidgets(3));
      for (var i = 0; i < 3; i++) {
        expect(
          tester.getSize(buttons.at(i)).width,
          closeTo(frame.width / 3, 0.01),
        );
        expect(tester.getSize(buttons.at(i)).height, 32);
        expect(find.bySemanticsLabel(RegExp('${1132 + i}ms')), findsOneWidget);
        await tester.tap(buttons.at(i));
        await tester.pump();
        expect(taps, i + 1);
      }
      await tester.pumpAndSettle();
      await tester.pumpWidget(_host(started: true));
      await tester.pump(const Duration(milliseconds: 70));
      expect(tester.getCenter(ring).dx, inExclusiveRange(82, 192));
      expect(buttons, findsNWidgets(3));
      expect(buttons.hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 190));
      expect(tester.getRect(section), frame);
      expect(tester.element(ring), same(element));
      expect(tester.getSize(ring), const Size.square(82));
      expect(
        tester.getCenter(ring).dy,
        closeTo(tester.getCenter(bars.at(1)).dy, 0.01),
      );
      final titleCenter =
          (tester.getTopLeft(find.byIcon(SurgeIcons.traffic)).dx +
              tester.getTopRight(find.text('流量统计')).dx) /
          2;
      expect(tester.getCenter(ring).dx, closeTo(titleCenter, 0.01));
      expect(tester.getCenter(ring).dx, closeTo(82, 1));
      expect(find.byType(OverviewRingReadout), findsNothing);
      expect(find.byType(OverviewTrafficMetrics), findsOneWidget);
      expect(tester.widget<OverviewTrafficRing>(ring).connected, isTrue);
      await tester.pumpWidget(_host(paused: true, traffic: totals));
      await tester.pumpAndSettle();
      expect(tester.widget<OverviewTrafficRing>(ring).connected, isFalse);
      expect(
        tester
            .widget<OverviewTrafficMetrics>(find.byType(OverviewTrafficMetrics))
            .traffic,
        totals,
      );
      expect(bars, findsNWidgets(3));
      await tester.pumpWidget(_host(reduceMotion: true));
      expect(tester.getCenter(ring).dx, closeTo(192, 0.01));
      expect(tester.getRect(section), frame);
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
        final horizontal =
            (width >= 360 && scale == 1) || (width >= 384 && scale == 1.2);
        expect(bars, horizontal ? findsNothing : findsNWidgets(3));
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
