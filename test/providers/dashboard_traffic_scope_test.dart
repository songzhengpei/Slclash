import 'dart:async';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CountRuntime extends CommonAction {
  int calls = 0;

  @override
  void updateRunTime() => calls++;
}

void main() {
  final history = overviewTrafficHistory;
  const speed = Traffic(up: 400, down: 500);
  const total = Traffic(up: 4000, down: 5000);
  const snapshot = TrafficSnapshot(traffic: speed, totalTraffic: total);

  tearDown(() {
    history.syncSession(null, null);
    currentSpeedNotifier.value = const Traffic();
  });

  void toggle(ProviderContainer container) {
    container
        .read(appSettingProvider.notifier)
        .update(
          (state) =>
              state.copyWith(onlyStatisticsProxy: !state.onlyStatisticsProxy),
        );
  }

  testWidgets(
    'one traffic timer on dashboard, six runtime updates per 30s elsewhere',
    (tester) async {
      final runtime = _CountRuntime();
      final stale = Completer<TrafficSnapshot?>();
      var samples = 0;
      final c = ProviderContainer(
        overrides: [
          commonActionProvider.overrideWith(() => runtime),
          dashboardTrafficReaderProvider.overrideWithValue((_) async {
            samples++;
            return samples == 2 ? stale.future : null;
          }),
        ],
      );
      try {
        final setup = c.read(setupActionProvider.notifier);
        setup.startTime = DateTime.now().subtract(const Duration(minutes: 1));
        setup.reconcileUiStatsTimerIfNeeded();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(samples, 2);
        final nav = c.read(currentPageLabelProvider.notifier);
        nav.toProfiles();
        nav.toPage(PageLabel.dashboard);
        stale.complete(snapshot);
        await tester.pump();
        expect(history.value, isEmpty);
        nav.toProfiles();
        final before = runtime.calls;
        await tester.pump(const Duration(seconds: 4));
        nav.toPage(PageLabel.tools);
        await tester.pump(const Duration(seconds: 1));
        expect(runtime.calls - before, 1);
        await tester.pump(const Duration(seconds: 25));
        expect(runtime.calls - before, 6);
        expect(samples, 2);
        c.read(appForegroundProvider.notifier).set(false);
        await tester.pump(const Duration(seconds: 30));
        expect(runtime.calls - before, 6);
        c.read(appForegroundProvider.notifier).set(true);
        await tester.pump(const Duration(seconds: 5));
        expect(runtime.calls - before, 8);
        nav.toPage(PageLabel.dashboard);
        setup.reconcileUiStatsTimerIfNeeded();
        await tester.pump(const Duration(seconds: 1));
        expect(samples, 3);
        await tester.pump(const Duration(seconds: 1));
        expect(samples, 4);
      } finally {
        c.dispose();
      }
    },
  );

  test(
    'scope resets samples and rejects late reads even after two toggles',
    () async {
      final pending = Completer<TrafficSnapshot?>();
      final container = ProviderContainer(
        overrides: [
          dashboardTrafficReaderProvider.overrideWithValue(
            (_) => pending.future,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupActionProvider);
      history.syncSession(DateTime(2026), 1);
      final generation = history.generation;
      final session = history.sessionGeneration;
      history.append(generation, speed);
      currentSpeedNotifier.value = speed;
      final read = container
          .read(commonActionProvider.notifier)
          .updateTraffic();
      toggle(container);
      toggle(container);
      expect(history.sessionGeneration, session);
      expect(history.generation, generation + 2);
      expect(history.value, isEmpty);
      expect(currentSpeedNotifier.value, const Traffic());
      history.append(generation, speed);
      expect(history.value, isEmpty);
      pending.complete(snapshot);
      await read;
      expect(container.read(totalTrafficProvider), const Traffic());
      expect(container.read(overviewTotalScopeProvider), isNull);
    },
  );

  test(
    'pause retains actual totals and scope until a valid new reading',
    () async {
      TrafficSnapshot? next = snapshot;
      final container = ProviderContainer(
        overrides: [
          dashboardTrafficReaderProvider.overrideWithValue((_) async => next),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupActionProvider);
      final read = container.read(commonActionProvider.notifier).updateTraffic;
      expect(container.read(overviewTotalScopeProvider), isNull);
      await read();
      container.read(isSmartStoppedProvider.notifier).set(true);
      expect(container.read(totalTrafficProvider), total);
      expect(container.read(overviewTotalScopeProvider), isTrue);
      toggle(container);
      expect(container.read(appSettingProvider).onlyStatisticsProxy, isFalse);
      expect(container.read(totalTrafficProvider), total);
      expect(container.read(overviewTotalScopeProvider), isTrue);
      container.read(isSmartStoppedProvider.notifier).set(false);
      next = null;
      await read();
      expect(container.read(totalTrafficProvider), total);
      expect(container.read(overviewTotalScopeProvider), isTrue);
      // Matching counters can still have different scopes.
      next = snapshot;
      await read();
      expect(container.read(totalTrafficProvider), total);
      expect(container.read(overviewTotalScopeProvider), isFalse);
      container
          .read(overviewTotalScopeProvider.notifier)
          .publish(const Traffic(), onlyProxy: null);
      toggle(container);
      expect(container.read(overviewTotalScopeProvider), isNull);
      expect(container.read(totalTrafficProvider), const Traffic());
    },
  );

  testWidgets(
    'timer rejects pending old scope, then accepts first valid zero',
    (tester) async {
      final old = Completer<TrafficSnapshot?>();
      final scopes = <bool>[];
      final container = ProviderContainer(
        overrides: [
          dashboardTrafficReaderProvider.overrideWithValue((onlyProxy) async {
            scopes.add(onlyProxy);
            return switch (scopes.length) {
              1 => snapshot,
              2 => await old.future,
              3 => null,
              _ => const TrafficSnapshot(),
            };
          }),
        ],
      );
      try {
        final setup = container.read(setupActionProvider.notifier);
        setup.startTime = DateTime.now().subtract(const Duration(minutes: 1));
        setup.reconcileUiStatsTimerIfNeeded();
        await tester.pump();
        expect(container.read(totalTrafficProvider), total);
        await tester.pump(const Duration(seconds: 1));
        toggle(container);
        old.complete(snapshot);
        await tester.pump();
        expect(currentSpeedNotifier.value, const Traffic());
        await tester.pump(const Duration(seconds: 1));
        expect(container.read(overviewTotalScopeProvider), isTrue);
        expect(container.read(totalTrafficProvider), total);
        await tester.pump(const Duration(seconds: 1));
        expect(scopes, [true, true, false, false]);
        expect(container.read(overviewTotalScopeProvider), isFalse);
        expect(container.read(totalTrafficProvider), const Traffic());
      } finally {
        container.dispose();
      }
    },
  );
}
