import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/network_diagnostics_models.dart';
import 'package:fl_clash/common/network_diagnostics_revision.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_bento_grid.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DashboardResponsiveLayout _layout(double width) {
  return DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: DashboardResponsiveLayout.referenceViewportHeight,
    textScaler: TextScaler.noScaling,
  );
}

class _OfflineProbeClient implements HttpClient {
  _OfflineProbeClient(this.requests, [this.gate]);
  final Future<void>? gate;
  final List<Uri> requests;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requests.add(url);
    if (gate != null) await gate;
    throw const SocketException('offline probe');
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(
  DashboardResponsiveLayout layout, {
  Widget? child,
  bool autoRefresh = false,
}) {
  final textTheme = buildSlclashTextTheme();
  final typography = SurgeTypography.fromTextTheme(textTheme);
  return ProviderScope(
    overrides: [
      uiAutoRefreshEnabledProvider.overrideWithValue(autoRefresh),
      currentPageLabelProvider.overrideWithValue(PageLabel.dashboard),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      theme: ThemeData(
        textTheme: textTheme,
        extensions: [SurgeTheme.light(), typography],
      ),
      home: Scaffold(
        body: SizedBox(
          width: layout.viewportWidth,
          height: 720,
          child:
              child ??
              OverviewModuleBlock(
                layout: layout,
                module: DashboardModule.latency,
              ),
        ),
      ),
    ),
  );
}

void _expectProbeRounds(List<Uri> requests, int count) {
  final probes = NetworkDiagnosticTarget.all
      .map((target) => Uri.parse(target.probeUrl))
      .toSet();
  // YouTube also issues a separate route lookup after measuring latency.
  expect(
    requests.where(probes.contains),
    unorderedEquals([for (var i = 0; i < count; i++) ...probes]),
  );
}

void main() {
  setUp(OverviewLatencyHostLifecycle.reset);

  testWidgets(
    'narrow station samples announce complete readings without a live probe',
    (tester) async {
      final layout = _layout(320);
      await tester.pumpWidget(
        _app(
          layout,
          child: DashboardBentoGrid(
            layout: layout,
            modules: const [DashboardModule.latency],
            tileBuilder: (layout, module) => OverviewModuleBlock(
              layout: layout,
              module: module,
              preview: true,
              sample: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'GitHub, 香港, 68 ms',
        'YouTube, 日本, 142 ms',
        'ChatGPT, 新加坡, 103 ms',
      ]) {
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(label))),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const ValueKey(DashboardModule.latency)));
      await tester.pump(const Duration(seconds: 61));
      expect(OverviewLatencyHostLifecycle.mounts, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only a long press on the module opens the editor', (
    tester,
  ) async {
    final layout = _layout(384);
    final edits = <DashboardModule>[];
    await tester.pumpWidget(
      _app(
        layout,
        child: DashboardBentoGrid(
          layout: layout,
          modules: const [DashboardModule.traffic],
          onLongPressModule: edits.add,
          tileBuilder: (layout, module) => OverviewModuleBlock(
            layout: layout,
            module: module,
            preview: true,
            sample: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final tile = find.byKey(const ValueKey(DashboardModule.traffic));
    await tester.tap(tile);
    expect(edits, isEmpty);
    await tester.longPress(tile);
    expect(edits, [DashboardModule.traffic]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'delayed preferences and hidden rows never mount a probe, swapping keeps its session',
    (tester) async {
      final layout = _layout(384);
      Future<void> display(
        List<DashboardModule> modules, {
        bool ready = true,
      }) async {
        await tester.pumpWidget(
          _app(
            layout,
            child: DashboardBentoGrid(
              layout: layout,
              modules: ready ? modules : const [],
              tileBuilder: (layout, module) => module == DashboardModule.latency
                  ? OverviewModuleBlock(layout: layout, module: module)
                  : const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      const active = [DashboardModule.usage, DashboardModule.latency];
      const hidden = [DashboardModule.runtime, DashboardModule.usage];
      await display(active, ready: false);
      await display(hidden);
      expect(OverviewLatencyHostLifecycle.mounts, 0);
      await display(active);
      final station = find.byType(OverviewModuleBlock);
      final initial = tester.getTopLeft(station);
      await display(active.reversed.toList());
      expect(tester.getTopLeft(station).dy, lessThan(initial.dy));
      expect(OverviewLatencyHostLifecycle.mounts, 1);
      expect(OverviewLatencyHostLifecycle.disposes, 0);
      await display(hidden);
      expect(station, findsNothing);
      expect(OverviewLatencyHostLifecycle.disposes, 1);
      await tester.pump(const Duration(seconds: 61));
      await display(active);
      expect(OverviewLatencyHostLifecycle.mounts, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(OverviewLatencyHostLifecycle.disposes, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'session changes reuse the host while automatic refresh is disabled',
    (tester) async {
      await tester.pumpWidget(_app(_layout(384)));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OverviewModuleBlock)),
        listen: false,
      );
      for (final (runtime, paused) in <(int?, bool)>[
        (100, false),
        (null, true),
        (200, false),
        (null, false),
      ]) {
        container.read(runTimeProvider.notifier).value = runtime;
        container.read(isSmartStoppedProvider.notifier).set(paused);
        await tester.pump(const Duration(milliseconds: 16));
        expect(OverviewLatencyHostLifecycle.mounts, 1);
        expect(OverviewLatencyHostLifecycle.disposes, 0);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
      expect(OverviewLatencyHostLifecycle.disposes, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final disposeEarly in [false, true]) {
    testWidgets(
      disposeEarly
          ? 'disposing at 199 ms cancels the queued route refresh'
          : 'an active host probes each station once at 200 ms after a route change',
      (tester) async {
        await tester.pumpWidget(_app(_layout(384), autoRefresh: true));
        final requests = <Uri>[];
        final queue = <Timer>[];
        // Capture the real timers created synchronously by the two revisions.
        // An unmounted guard alone must not satisfy the cancellation test.
        HttpOverrides.runZoned(
          () => runZoned(
            () {
              NetworkDiagnosticsRevision.bump(reason: 'selection_success');
              NetworkDiagnosticsRevision.bump(reason: 'selection_success');
            },
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, callback) {
                final timer = parent.createTimer(zone, duration, callback);
                if (duration == const Duration(milliseconds: 200)) {
                  queue.add(timer);
                }
                return timer;
              },
            ),
          ),
          createHttpClient: (_) => _OfflineProbeClient(requests),
        );
        expect(queue, hasLength(2));
        expect(queue.first.isActive, isFalse);
        await tester.pump(const Duration(milliseconds: 199));
        expect(queue.last.isActive, isTrue);
        expect(requests, isEmpty);
        if (disposeEarly) {
          await tester.pumpWidget(const SizedBox.shrink());
          expect(queue.last.isActive, isFalse);
        }
        await tester.pump(const Duration(milliseconds: 1));
        final probes = NetworkDiagnosticTarget.all.map(
          (target) => Uri.parse(target.probeUrl),
        );
        if (disposeEarly) {
          expect(requests, isEmpty);
        } else {
          expect(requests.where(probes.contains), unorderedEquals(probes));
          await tester.pumpWidget(const SizedBox.shrink());
        }
        expect(OverviewLatencyHostLifecycle.disposes, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'foreground restarts one 60 s timer and background cancels a pending tick',
    (tester) async {
      await tester.pumpWidget(_app(_layout(384), autoRefresh: true));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OverviewModuleBlock)),
        listen: false,
      );
      final foreground = container.read(appForegroundProvider.notifier);
      // Cancel the startup probe before its coalescing window elapses.
      foreground.set(false);
      final requests = <Uri>[];
      final timers = <Timer>[];
      late Timer pending;
      void resume() {
        HttpOverrides.runZoned(
          () => runZoned(
            () => foreground.set(true),
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, callback) {
                final timer = parent.createTimer(zone, duration, callback);
                if (duration == const Duration(milliseconds: 200)) {
                  pending = timer;
                }
                return timer;
              },
              createPeriodicTimer: (self, parent, zone, duration, callback) {
                final timer = parent.createPeriodicTimer(
                  zone,
                  duration,
                  callback,
                );
                if (duration == const Duration(seconds: 60)) {
                  timers.add(timer);
                }
                return timer;
              },
            ),
          ),
          createHttpClient: (_) => _OfflineProbeClient(requests),
        );
      }

      resume();
      expect(timers, hasLength(1));
      await tester.pump(const Duration(milliseconds: 200));
      _expectProbeRounds(requests, 1);
      await tester.pump(const Duration(milliseconds: 59999));
      expect(timers.single.tick, 1);
      _expectProbeRounds(requests, 1);
      await tester.pump(const Duration(milliseconds: 1));
      _expectProbeRounds(requests, 2);

      // The second periodic callback has fired, but its probe is still queued.
      await tester.pump(const Duration(milliseconds: 59999));
      expect(timers.single.tick, 2);
      expect(pending.isActive, isTrue);
      foreground.set(false);
      expect(pending.isActive, isFalse);
      expect(timers.single.isActive, isFalse);
      await tester.pump(const Duration(seconds: 61));
      _expectProbeRounds(requests, 2);

      resume();
      expect(timers, hasLength(2));
      expect(timers.last.isActive, isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      _expectProbeRounds(requests, 3);
      await tester.pump(const Duration(seconds: 60));
      _expectProbeRounds(requests, 4);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(timers.last.isActive, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'live station edges retest once, busy taps are ignored and a long press edits',
    (tester) async {
      final layout = _layout(320);
      final edits = <DashboardModule>[];
      final requests = <Uri>[];
      final gate = Completer<void>();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(
          _app(
            layout,
            child: DashboardBentoGrid(
              layout: layout,
              modules: const [DashboardModule.latency],
              onLongPressModule: edits.add,
              tileBuilder: (layout, module) =>
                  OverviewModuleBlock(layout: layout, module: module),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tile = tester.getRect(
          find.byKey(const ValueKey(DashboardModule.latency)),
        );
        final left = tile.centerLeft + const Offset(2, 0);
        final right = tile.centerRight - const Offset(2, 0);
        expect(requests, isEmpty);
        await tester.tapAt(left);
        await tester.pump();
        _expectProbeRounds(requests, 1);
        expect(find.text(AppLocalizations.current.checking), findsNWidgets(3));
        await tester.tapAt(right);
        await tester.pump();
        _expectProbeRounds(requests, 1);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text(AppLocalizations.current.timeout), findsNWidgets(3));
        await tester.tapAt(right);
        await tester.pumpAndSettle();
        _expectProbeRounds(requests, 2);
        expect(edits, isEmpty);
        await tester.longPressAt(tile.center);
        await tester.pumpAndSettle();
        expect(edits, [DashboardModule.latency]);
        _expectProbeRounds(requests, 2);
        await tester.pumpWidget(const SizedBox.shrink());
      }, createHttpClient: (_) => _OfflineProbeClient(requests, gate.future));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reflow breakpoint does not remount OverviewLatencyHost state', (
    tester,
  ) async {
    final wide = _layout(384);
    final narrow = _layout(225);
    expect(wide.requiresReflow, isFalse);
    expect(narrow.requiresReflow, isTrue);

    await tester.pumpWidget(_app(wide));
    await tester.pump();
    expect(OverviewLatencyHostLifecycle.mounts, 1);
    expect(OverviewLatencyHostLifecycle.disposes, 0);

    await tester.pumpWidget(_app(narrow));
    await tester.pump();
    expect(
      OverviewLatencyHostLifecycle.mounts,
      1,
      reason: 'false → true reflow must keep LatencyHost state',
    );
    expect(OverviewLatencyHostLifecycle.disposes, 0);

    await tester.pumpWidget(_app(wide));
    await tester.pump();
    expect(
      OverviewLatencyHostLifecycle.mounts,
      1,
      reason: 'true → false reflow must keep LatencyHost state',
    );
    expect(OverviewLatencyHostLifecycle.disposes, 0);
    expect(tester.takeException(), isNull);
  });
}
