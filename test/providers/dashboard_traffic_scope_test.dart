import 'dart:async';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
