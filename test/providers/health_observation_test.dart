import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/health_observation.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Lease extends Fake implements MediaProbeBatch {
  int closes = 0;

  @override
  Future<void> close() async {
    closes++;
  }
}

class _Scheduler extends HealthObservationScheduler {
  @override
  DateTime currentTime = DateTime.utc(2026);
  final runs = <HealthObservationRun>[];
  final leases = <_Lease>[];
  final pending = <Completer<MediaProbeOutcome>>[];

  @override
  Future<MediaProbeOutcome> observe(HealthObservationRun run) {
    final lease = _Lease();
    run.attach(lease);
    leases.add(lease);
    runs.add(run);
    final reply = Completer<MediaProbeOutcome>();
    pending.add(reply);
    return reply.future;
  }
}

void main() {
  const key = 'media-check-observe-settings-v1';
  Future<SharedPreferences> storage() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final old = preferences.sharedPreferencesCompleter;
    if (!old.isCompleted) await old.future;
    preferences.sharedPreferencesCompleter = Completer<SharedPreferences?>()
      ..complete(prefs);
    addTearDown(() => preferences.sharedPreferencesCompleter = old);
    return prefs;
  }

  ProviderContainer mount(_Scheduler scheduler) {
    final container = ProviderContainer(
      overrides: [
        healthObservationSchedulerProvider.overrideWith(() => scheduler),
      ],
    );
    container.read(healthObservationSchedulerProvider);
    return container;
  }

  Future<_Scheduler> start(WidgetTester tester) async {
    await storage();
    final scheduler = _Scheduler();
    final container = mount(scheduler);
    addTearDown(container.dispose);
    await tester.pump();
    scheduler.currentTime = scheduler.currentTime.add(
      const Duration(seconds: 31),
    );
    scheduler.setEnabled(true);
    scheduler.markEngineReady();
    await tester.pump(const Duration(milliseconds: 1));
    expect(scheduler.currentState.isObserving, isTrue);
    return scheduler;
  }

  group('healthObservationOneShotDelay', () {
    test('returns null when disabled', () {
      final now = DateTime(2026, 1, 1, 12);

      expect(
        healthObservationOneShotDelay(
          enabled: false,
          now: now,
          nextEligibleAt: now.add(const Duration(minutes: 10)),
        ),
        isNull,
      );
    });

    test('runs immediately without a next eligible time', () {
      final now = DateTime(2026, 1, 1, 12);

      expect(
        healthObservationOneShotDelay(enabled: true, now: now),
        Duration.zero,
      );
    });

    test('runs immediately when next eligible time has passed', () {
      final now = DateTime(2026, 1, 1, 12);

      expect(
        healthObservationOneShotDelay(
          enabled: true,
          now: now,
          nextEligibleAt: now.subtract(const Duration(seconds: 1)),
        ),
        Duration.zero,
      );
    });

    test('waits until future next eligible time', () {
      final now = DateTime(2026, 1, 1, 12);

      expect(
        healthObservationOneShotDelay(
          enabled: true,
          now: now,
          nextEligibleAt: now.add(const Duration(minutes: 7)),
        ),
        const Duration(minutes: 7),
      );
    });

    test('uses retry delay before next eligible time', () {
      final now = DateTime(2026, 1, 1, 12);

      expect(
        healthObservationOneShotDelay(
          enabled: true,
          now: now,
          nextEligibleAt: now.add(const Duration(minutes: 7)),
          retryDelay: const Duration(seconds: 30),
        ),
        const Duration(seconds: 30),
      );
    });
  });

  group('healthObservationWorkerCount', () {
    test('returns zero without eligible proxies', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 0,
          appForeground: true,
        ),
        0,
      );
    });

    test('caps foreground workers at ten', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: true,
        ),
        10,
      );
    });

    test('caps background workers at five', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: false,
        ),
        5,
      );
    });

    test('uses up to five workers on cellular and pauses when screen is off', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: true,
          cellular: true,
        ),
        5,
      );
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: true,
          screenOn: false,
        ),
        0,
      );
    });

    test('pauses in power save mode', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: true,
          powerSaveMode: true,
        ),
        0,
      );
    });

    test('uses up to five workers when network is power limited', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: true,
          networkPowerLimited: true,
        ),
        5,
      );
    });

    test(
      'uses up to five workers when both cellular and networkPowerLimited',
      () {
        expect(
          healthObservationWorkerCount(
            eligibleProxyCount: 12,
            appForeground: true,
            cellular: true,
            networkPowerLimited: true,
          ),
          5,
        );
      },
    );

    test('uses ten workers when network is not power limited', () {
      expect(
        healthObservationWorkerCount(
          eligibleProxyCount: 12,
          appForeground: true,
          networkPowerLimited: false,
        ),
        10,
      );
    });
  });

  group('healthObservationIsCellular', () {
    test('detects mobile connectivity', () {
      expect(
        healthObservationIsCellular([
          ConnectivityResult.wifi,
          ConnectivityResult.mobile,
        ]),
        isTrue,
      );
    });

    test('ignores non-cellular connectivity', () {
      expect(
        healthObservationIsCellular([
          ConnectivityResult.vpn,
          ConnectivityResult.wifi,
        ]),
        isFalse,
      );
    });
  });

  testWidgets('first enable and restart use the same supported interval', (
    tester,
  ) async {
    final prefs = await storage();
    final first = _Scheduler();
    final a = mount(first);
    first.setEnabled(true);
    await tester.pump();
    expect(first.currentState.intervalMinutes, 60);
    expect(jsonDecode(prefs.getString(key)!)['interval-minutes'], 60);
    a.dispose();
    final next = _Scheduler();
    final b = mount(next);
    await tester.pump();
    expect(next.currentState.enabled, isTrue);
    expect(next.currentState.intervalMinutes, 60);
    next.setIntervalMinutes(2);
    expect(next.currentState.intervalMinutes, 2);
    next.setIntervalMinutes(10);
    expect(next.currentState.intervalMinutes, 60);
    await tester.pump();
    b.dispose();
  });

  testWidgets(
    'early stop beats old settings including invalid ten minute values',
    (tester) async {
      final prefs = await storage();
      await prefs.setString(
        key,
        jsonEncode({'enabled': true, 'interval-minutes': 10}),
      );
      final scheduler = _Scheduler();
      final container = mount(scheduler);
      scheduler.setEnabled(false);
      scheduler.markEngineReady();
      await tester.pump(const Duration(minutes: 5));
      expect(scheduler.currentState.enabled, isFalse);
      expect(scheduler.currentState.intervalMinutes, 60);
      expect(scheduler.runs, isEmpty);
      expect(jsonDecode(prefs.getString(key)!)['enabled'], false);
      container.dispose();
    },
  );

  testWidgets(
    'disable releases immediately and an old completion cannot end the new run',
    (tester) async {
      final scheduler = await start(tester);
      scheduler.setEnabled(false);
      expect(scheduler.currentState.isObserving, isFalse);
      expect(scheduler.runs.single.cancelled, isTrue);
      expect(scheduler.leases.single.closes, 1);
      scheduler.setEnabled(true);
      await tester.pump(const Duration(milliseconds: 1));
      expect(scheduler.runs, hasLength(2));
      scheduler.pending.first.complete((success: true, skipReason: null));
      await tester.pump();
      expect(scheduler.currentState.isObserving, isTrue);
      expect(scheduler.currentState.successfulObservations, 0);
      scheduler.pending.last.complete((success: true, skipReason: null));
      await tester.pump();
      expect(scheduler.currentState.successfulObservations, 1);
      expect(scheduler.leases.last.closes, 1);
      scheduler.setEnabled(false);
    },
  );

  testWidgets(
    'continuous progress survives ten minutes, permanent stall releases and retries',
    (tester) async {
      final scheduler = await start(tester);
      Future<void> advance(Duration d) async {
        scheduler.currentTime = scheduler.currentTime.add(d);
        await tester.pump(d);
      }

      for (var i = 0; i < 16; i++) {
        await advance(const Duration(seconds: 40));
        scheduler.runs.single.progress();
      }
      expect(scheduler.currentState.isObserving, isTrue);
      await advance(const Duration(seconds: 45));
      expect(scheduler.currentState.lastSkippedReason, 'watchdogReset');
      expect(scheduler.currentState.isObserving, isFalse);
      expect(scheduler.leases.single.closes, 1);
      await advance(const Duration(minutes: 2));
      expect(scheduler.runs, hasLength(2));
      scheduler.setEnabled(false);
      await advance(const Duration(minutes: 5));
      expect(scheduler.runs, hasLength(2));
      expect(scheduler.leases.last.closes, 1);
    },
  );

  testWidgets(
    'persists last-run-at across restarts and clamps rolled-back future timestamps',
    (tester) async {
      final prefs = await storage();
      final first = _Scheduler();
      final c1 = mount(first);
      await tester.pump();
      first.currentTime = first.currentTime.add(const Duration(seconds: 31));
      first.setEnabled(true);
      first.markEngineReady();
      await tester.pump(const Duration(milliseconds: 1));
      expect(first.runs, hasLength(1));

      final completedAt = first.currentTime;
      first.pending.single.complete((success: true, skipReason: null));
      await tester.pump();
      final stored = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
      expect(stored['last-run-at'], completedAt.millisecondsSinceEpoch);
      c1.dispose();

      // Restart 10 minutes later: should restore lastCompletedAt and wait 50m,
      // not re-probe 30s after startup.
      final restarted = _Scheduler()
        ..currentTime = completedAt.add(const Duration(minutes: 10));
      final c2 = mount(restarted);
      await tester.pump();
      restarted.markEngineReady();
      restarted.currentTime = restarted.currentTime.add(
        const Duration(minutes: 1),
      );
      await tester.pump(const Duration(minutes: 1));
      expect(restarted.currentState.lastCompletedAt, completedAt);
      expect(
        restarted.currentState.nextEligibleAt,
        completedAt.add(const Duration(minutes: 60)),
      );
      expect(restarted.runs, isEmpty);
      c2.dispose();

      // Clock rollback (last-run-at in the future): ignore future timestamp.
      await prefs.setString(
        key,
        jsonEncode({
          'enabled': true,
          'interval-minutes': 60,
          'last-run-at': completedAt
              .add(const Duration(hours: 3))
              .millisecondsSinceEpoch,
        }),
      );
      final rolledBack = _Scheduler()..currentTime = completedAt;
      final c3 = mount(rolledBack);
      await tester.pump();
      expect(rolledBack.currentState.lastCompletedAt, isNull);
      expect(rolledBack.currentState.nextEligibleAt, isNull);
      c3.dispose();
    },
  );

  testWidgets(
    'observationPaused backs off for the regular interval without spinning and resumes on foreground',
    (tester) async {
      await storage();
      final scheduler = _Scheduler();
      final container = mount(scheduler);
      addTearDown(container.dispose);
      await tester.pump();
      container.read(appForegroundProvider.notifier).set(false);
      scheduler.onLifecycleChanged(scheduler.currentTime);
      scheduler.currentTime = scheduler.currentTime.add(
        const Duration(seconds: 31),
      );
      scheduler.setEnabled(true);
      scheduler.markEngineReady();
      await tester.pump(const Duration(milliseconds: 1));
      expect(scheduler.runs, hasLength(1));

      final pausedAt = scheduler.currentTime;
      scheduler.pending.single.complete((
        success: false,
        skipReason: 'observationPaused',
      ));
      await tester.pump();
      expect(scheduler.currentState.lastSkippedReason, 'observationPaused');
      expect(
        scheduler.currentState.nextEligibleAt,
        pausedAt.add(const Duration(minutes: 60)),
      );

      // Stay in background with screen off for 15 minutes: must not spin on
      // 30s or 5m retries.
      for (var i = 0; i < 15; i++) {
        scheduler.currentTime = scheduler.currentTime.add(
          const Duration(minutes: 1),
        );
        await tester.pump(const Duration(minutes: 1));
      }
      expect(scheduler.runs, hasLength(1));

      // Returning to foreground while overdue requests soon immediately.
      container.read(appForegroundProvider.notifier).set(true);
      await tester.pump(const Duration(milliseconds: 1));
      expect(scheduler.runs, hasLength(2));
      scheduler.setEnabled(false);
    },
  );
}
