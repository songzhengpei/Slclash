import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/resources/resource_update_plan.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';

const _mode = 'resource_auto_update_mode';
const _history = 'resource_update_history_v1';
const _all = ['geoip', 'geosite', 'mmdb', 'asn'];
const _one = ['geoip'];

class _Fixture {
  final store = <String, String>{};
  final calls = <String>[];
  DateTime now = DateTime.utc(2026, 3, 1, 23, 58);
  bool active = true;
  Future<String> Function(String) update = (_) async => '';
  late ResourceUpdatePlan plan = create();

  ResourceUpdatePlan create({
    Future<String?> Function(String)? read,
    Future<bool> Function(String, String)? write,
  }) => ResourceUpdatePlan(
    read: read ?? (key) async => store[key],
    write:
        write ??
        (key, value) async {
          store[key] = value;
          return true;
        },
    now: () => now,
    storageTimeout: const Duration(milliseconds: 100),
  );

  Map<String, dynamic> get records => jsonDecode(store[_history]!);

  Future<void> run({bool automatic = true, List<String> keys = _all}) {
    calls.clear();
    return plan.run(
      keys: keys,
      automatic: automatic,
      active: () => active,
      update: (key, isCurrent) async {
        if (!isCurrent()) return null;
        calls.add(key);
        return update(key);
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Fixture f;
  setUp(() {
    f = _Fixture();
  });

  List<String> captureDiagnostics() {
    const channel = MethodChannel('slclash/beta_diagnostics');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final methods = <String>[];
    BetaDiagnostics.overrideAvailableForTesting = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method != 'clear') return true;
      return {
        'version': '1.0.0',
        'build': 1,
        'enabled': true,
        'sinceMs': 1000,
        'nowMs': 1000,
        'lost': 0,
        'rows': [],
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      BetaDiagnostics.overrideAvailableForTesting = null;
    });
    return methods;
  }

  test('off and not-due resources never appear as pending', () async {
    final methods = captureDiagnostics();
    await f.plan.setMode('off');
    await f.run();
    expect(methods, isEmpty);
    await f.plan.setMode('daily');
    await f.run();
    expect(methods, [
      for (final _ in _all) ...['begin', 'finish'],
    ]);
    methods.clear();
    await f.run();
    expect(methods, isEmpty);
  });

  test(
    'clearing during one update suppresses the rest of that batch',
    () async {
      final methods = captureDiagnostics();
      final entered = Completer<void>();
      final reply = Completer<String>();
      f.update = (key) async {
        if (key != _all.first) return '';
        entered.complete();
        return reply.future;
      };
      final batch = f.run();
      await entered.future;
      expect(methods, ['begin']);
      await BetaDiagnostics.clear();
      reply.complete('');
      await batch;
      expect(f.calls, _all);
      expect(methods, ['begin', 'clear']);
    },
  );

  test('only dispatched resources contribute outcomes', () async {
    final methods = captureDiagnostics();
    final events = <DiagnosticEvent>[];
    BetaDiagnostics.observerForTesting = (event, _) => events.add(event);
    addTearDown(() => BetaDiagnostics.observerForTesting = null);
    await f.plan.run(
      keys: _all,
      automatic: true,
      active: () => true,
      update: (key, _) async => switch (key) {
        'geoip' => '',
        'geosite' => CoreCommandOutcome.unconfirmed,
        'mmdb' => throw TimeoutException('temporary'),
        _ => null,
      },
    );
    expect(events, [
      DiagnosticEvent.resourceSuccess,
      DiagnosticEvent.resourceUnconfirmed,
      DiagnosticEvent.resourceFailed,
    ]);
    expect(methods, [
      for (var i = 0; i < 3; i++) ...['begin', 'finish'],
      'begin',
      'end',
    ]);
  });

  for (final failed in [_all.first, _all.last]) {
    test('$failed failure does not advance the whole batch', () async {
      f.store['resource_auto_update_last_run'] =
          '${f.now.millisecondsSinceEpoch}';
      f.update = (key) async => key == failed ? 'HTTP 403: ?token=secret' : '';
      await f.run();
      expect(f.calls, _all);
      final entry = f.records[failed];
      expect(entry['attemptedAt'], f.now.millisecondsSinceEpoch);
      expect(entry['successAt'], 0);
      expect(entry['failure'], 'core');
      expect(f.store[_history], isNot(contains('secret')));
      f.plan = f.create();
      f.now = f.now.add(const Duration(minutes: 14));
      await f.run();
      expect(f.calls, isEmpty);
      f.update = (_) async => '';
      f.now = f.now.add(const Duration(minutes: 1));
      await f.run();
      expect(f.calls, [failed]);
      expect(f.records[failed]['successAt'], f.now.millisecondsSinceEpoch);
      expect(f.records[failed]['failure'], isNull);
      expect(f.records[failed]['failures'], 0);
      await f.run();
      expect(f.calls, isEmpty);
    });
  }

  test(
    'day boundaries use the current mode and a confirmed per-item success',
    () async {
      expect(await f.plan.loadMode(), 'everySevenDays');
      await f.run();
      f.now = DateTime.utc(2026, 3, 7);
      await f.run();
      expect(f.calls, isEmpty);
      f.now = DateTime.utc(2026, 3, 8);
      await f.run();
      expect(f.calls, _all);
      await f.plan.setMode('everyThreeDays');
      f.now = DateTime.utc(2026, 3, 10, 23, 59);
      await f.run();
      expect(f.calls, isEmpty);
      f.now = DateTime.utc(2026, 3, 11);
      await f.run();
      expect(f.calls, _all);
      f.now = DateTime.utc(2026, 3, 11, 23, 59);
      await f.run(automatic: false, keys: _one);
      await f.plan.setMode('daily');
      f.now = DateTime.utc(2026, 3, 12);
      await f.run();
      expect(f.calls, _all);
    },
  );

  test(
    'only confirmed success advances the prior success, even on manual updates',
    () async {
      await f.run();
      final previous = f.now.millisecondsSinceEpoch;
      f.now = f.now.add(const Duration(days: 7));
      f.update = (key) async => switch (key) {
        'geoip' => CoreCommandOutcome.unconfirmed,
        'geosite' => throw TimeoutException('secret'),
        'mmdb' => throw StateError('secret'),
        _ => '',
      };
      await f.run();
      expect(f.records['geoip']['failure'], 'unconfirmed');
      expect(f.records['geosite']['failure'], 'timeout');
      expect(f.records['mmdb']['failure'], 'transport');
      expect(f.records['geoip']['successAt'], previous);
      expect(f.records['asn']['successAt'], f.now.millisecondsSinceEpoch);
      f.update = (_) async => 'error at private address';
      await expectLater(
        f.run(automatic: false),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'detail',
            'geoip: error at private address',
          ),
        ),
      );
      expect(f.calls, _all);
      expect(f.records['geoip']['failure'], 'core');
      expect(f.store[_history], isNot(contains('private')));
      expect(f.store[_history], isNot(contains('secret')));
      await f.plan.setMode('off');
      f.update = (_) async => '';
      await f.run(automatic: false, keys: _one);
      expect(f.calls, _one);
      await f.plan.setMode('everyThreeDays');
      f.now = f.now.add(const Duration(hours: 1));
      await f.run();
      expect(f.calls, _all.skip(1));
    },
  );

  test(
    'only corroborated outages align retries and the cap survives restart',
    () async {
      f.update = (_) async => 'dial tcp: network is unreachable';
      await f.run(keys: _one);
      f.now = f.now.add(const Duration(minutes: 15));
      for (final minutes in [30, 60, 120, 240, 360, 360]) {
        await f.run();
        expect(f.calls, _all);
        final expected = f.now.add(Duration(minutes: minutes));
        for (final item in f.records.values) {
          expect(item['retryAt'], expected.millisecondsSinceEpoch);
        }
        f.plan = f.create();
        f.now = expected.subtract(const Duration(seconds: 1));
        await f.run();
        expect(f.calls, isEmpty);
        f.now = expected;
      }
    },
  );

  test(
    'one unreachable address and a DNS error do not suppress other resources',
    () async {
      f.update = (key) async => switch (key) {
        'geoip' => 'network is unreachable',
        'geosite' => 'lookup x: no such host',
        _ => '',
      };
      await f.run(keys: _one);
      f.now = f.now.add(const Duration(minutes: 15));
      await f.run();
      expect(f.calls, _all);
      f.now = f.now.add(const Duration(minutes: 15));
      await f.run();
      expect(f.calls, ['geosite']);
    },
  );

  for (final leave in [true, false]) {
    test(
      'busy admission and ${leave ? "leaving" : "disable then enable"} do not fabricate work',
      () async {
        final first = Completer<void>();
        final done = Completer<String>();
        f.update = (key) {
          first.complete();
          return done.future;
        };
        final batch = f.run();
        await first.future;
        expect(f.calls, _one);
        await f.run();
        expect(f.calls, isEmpty);
        await expectLater(f.run(automatic: false), throwsStateError);
        expect(f.store.containsKey(_history), isFalse);
        if (leave) {
          f.active = false;
        } else {
          await f.plan.setMode('off');
          await f.plan.setMode('daily');
        }
        done.complete('');
        await batch;
        expect(f.calls, isEmpty);
        expect(f.records.keys, _one);
        f.active = true;
        f.update = (_) async => '';
        await f.run();
        expect(f.calls, _all.skip(1));
      },
    );
  }

  test(
    'an older mode read cannot override off, even when the save is asynchronous',
    () async {
      final entered = Completer<void>();
      final stale = Completer<String>();
      f.plan = f.create(
        read: (key) async {
          if (!entered.isCompleted) {
            entered.complete();
            return stale.future;
          }
          return f.store[key];
        },
      );
      final old = f.plan.loadMode();
      await entered.future;
      await f.plan.setMode('off');
      stale.complete('daily');
      expect(await old, 'off');
      await f.run();
      expect(f.calls, isEmpty);
    },
  );

  test(
    'mode saves serialize and an unacknowledged cache change fails closed',
    () async {
      final first = Completer<bool>();
      final entered = Completer<void>();
      f.plan = f.create(
        write: (key, value) async {
          f.store[key] = value;
          if (value == 'daily') {
            entered.complete();
            return first.future;
          }
          return value != 'everyThreeDays';
        },
      );
      final enable = f.plan.setMode('daily');
      await entered.future;
      final disable = f.plan.setMode('off');
      expect(f.store[_mode], 'daily');
      first.complete(true);
      await Future.wait([enable, disable]);
      expect(f.store[_mode], 'off');
      await expectLater(f.plan.setMode('everyThreeDays'), throwsStateError);
      expect(f.store[_mode], 'everyThreeDays');
      expect(await f.plan.loadMode(), 'off');
      await f.run();
      expect(f.calls, isEmpty);
    },
  );

  test(
    'unavailable settings fail closed without blocking manual refresh',
    () async {
      f.plan = f.create(read: (_) async => throw StateError('unavailable'));
      await f.run();
      expect(f.calls, isEmpty);
      await f.run(automatic: false);
      expect(f.calls, _all);
      expect(f.store, isEmpty);
    },
  );

  test(
    'storage failure preserves process-local cooldown and later flushes all records',
    () async {
      var writable = false;
      f.plan = f.create(
        write: (key, value) async {
          if (!writable) return false;
          f.store[key] = value;
          return true;
        },
      );
      f.update = (key) async => key == 'geoip' ? 'bad file' : '';
      await f.run();
      expect(f.calls, _all);
      await f.run();
      expect(f.calls, isEmpty);
      writable = true;
      f.now = f.now.add(const Duration(minutes: 15));
      await f.run();
      expect(f.calls, _one);
      expect(f.records.keys, _all);
    },
  );

  test(
    'corrupt history and a clock rollback cannot hide due resources',
    () async {
      f.store[_history] = '{';
      await f.run(automatic: false);
      expect(f.calls, _all);
      f.now = f.now.subtract(const Duration(days: 8));
      f.update = (_) async => 'failure';
      await f.run();
      expect(f.calls, _all);
      await f.run();
      expect(f.calls, isEmpty);
    },
  );

  test(
    'a stalled read closes automatic scheduling but manual can still run',
    () async {
      final blocked = Completer<String?>();
      f.plan = f.create(read: (_) => blocked.future);
      await f.run();
      expect(f.calls, isEmpty);
      await f.run(automatic: false);
      expect(f.calls, _all);
      blocked.complete(null);
    },
  );

  test(
    'a stalled save does not block dispatch or issue overlapping history writes',
    () async {
      final blocked = Completer<bool>();
      final latest = Completer<void>();
      var count = 0;
      f.plan = f.create(
        write: (key, value) async {
          count++;
          if (count == 1) await blocked.future;
          f.store[key] = value;
          if (count == 2) latest.complete();
          return true;
        },
      );
      await f.run();
      expect(f.calls, _all);
      await f.run();
      expect(f.calls, isEmpty);
      f.update = (_) async => 'HTTP 503';
      await expectLater(f.run(automatic: false, keys: _one), throwsStateError);
      expect(f.calls, _one);
      expect(count, 1);
      blocked.complete(true);
      await latest.future;
      expect(count, 2);
      expect(f.records.keys, _all);
      expect(f.records['geoip']['failure'], 'core');
    },
  );

  test('a stalled mode save blocks automation until acknowledged', () async {
    final blocked = Completer<bool>();
    f.plan = f.create(
      write: (key, value) async {
        f.store[key] = value;
        return blocked.future;
      },
    );
    await expectLater(
      f.plan.setMode('daily'),
      throwsA(isA<TimeoutException>()),
    );
    await f.run();
    expect(f.calls, isEmpty);
    blocked.complete(true);
    await f.run();
    expect(f.calls, _all);
  });

  for (final leave in [true, false]) {
    test(
      'cancel before dispatch on ${leave ? "route exit" : "off then on"} records no attempt',
      () async {
        final waiting = Completer<void>();
        final ready = Completer<void>();
        final entered = <String>[];
        final pending = f.plan.run(
          keys: _all,
          automatic: true,
          active: () => f.active,
          update: (key, isCurrent) async {
            entered.add(key);
            if (!waiting.isCompleted) waiting.complete();
            await ready.future;
            if (!isCurrent()) return null;
            f.calls.add(key);
            return '';
          },
        );
        await waiting.future;
        if (leave) {
          f.active = false;
        } else {
          await f.plan.setMode('off');
          await f.plan.setMode('daily');
        }
        ready.complete();
        await pending;
        expect(entered, _one);
        expect(f.calls, isEmpty);
        expect(f.store.containsKey(_history), isFalse);
        f.active = true;
        await f.run();
        expect(f.calls, _all);
      },
    );
  }

  test(
    'cancellation stops dispatch even if the route is still mounted',
    () async {
      final entered = <String>[];
      await f.plan.run(
        keys: _all,
        automatic: true,
        active: () => true,
        update: (key, isCurrent) async {
          entered.add(key);
          return key == 'geoip' ? CoreCommandOutcome.unconfirmed : null;
        },
      );
      expect(entered, ['geoip', 'geosite']);
      expect(f.records.keys, _one);
      expect(f.records['geoip']['failure'], 'unconfirmed');
      await f.run();
      expect(f.calls, _all.skip(1));
    },
  );

  test(
    'manual error preserves sanitized core detail, redacts credentials/queries, and caps length',
    () async {
      f.update = (key) async => key == 'geoip'
          ? 'can\'t download GeoIP: Get "https://alice:topsecret@mirror.example.com:8443/geoip.dat?token=tok123&sig=xyz#frag": HTTP 403 Authorization: Bearer eyJsecret'
          : '';
      await expectLater(
        f.run(automatic: false, keys: _one),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'sanitized detail',
            allOf([
              startsWith('geoip: '),
              contains('https://mirror.example.com:8443/geoip.dat'),
              contains('HTTP 403'),
              isNot(contains('alice')),
              isNot(contains('topsecret')),
              isNot(contains('tok123')),
              isNot(contains('xyz')),
              isNot(contains('eyJsecret')),
            ]),
          ),
        ),
      );
      expect(f.records['geoip']['failure'], 'core');
      expect(f.store[_history], isNot(contains('mirror.example.com')));
      expect(f.store[_history], isNot(contains('topsecret')));

      final longError = 'download failed: ${'x' * 260}';
      f.update = (_) async => longError;
      await expectLater(
        f.run(automatic: false, keys: _one),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'capped detail',
            allOf([
              startsWith('geoip: '),
              endsWith('...'),
              hasLength(lessThanOrEqualTo('geoip: '.length + 200)),
            ]),
          ),
        ),
      );

      f.update = (_) => throw TimeoutException('secret-timeout');
      await expectLater(
        f.run(automatic: false, keys: _one),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'exception category',
            'geoip: timeout',
          ),
        ),
      );
    },
  );

  test(
    'runAutomatic reports busy skip, earliest retryAt backoff, and clean completion',
    () async {
      final started = Completer<void>();
      final gate = Completer<String>();
      final manual = f.plan.run(
        keys: _one,
        automatic: false,
        active: () => true,
        update: (key, _) {
          started.complete();
          return gate.future;
        },
      );
      await started.future;
      final skipped = await f.plan.runAutomatic(
        keys: _all,
        active: () => true,
        update: (_, _) async => '',
      );
      expect(skipped.completed, isFalse);
      expect(skipped.skippedBecauseBusy, isTrue);
      gate.complete('');
      await manual;

      final partial = await f.plan.runAutomatic(
        keys: _all,
        active: () => true,
        update: (key, _) async => key == 'geosite' ? 'HTTP 502' : '',
      );
      expect(partial.completed, isTrue);
      expect(partial.skippedBecauseBusy, isFalse);
      expect(partial.hasDue, isFalse);
      expect(
        partial.nextRetryAt,
        f.now.add(const Duration(minutes: 15)).millisecondsSinceEpoch,
      );

      f.now = f.now.add(const Duration(minutes: 15));
      final recovered = await f.plan.runAutomatic(
        keys: _all,
        active: () => true,
        update: (_, _) async => '',
      );
      expect(recovered.completed, isTrue);
      expect(recovered.hasDue, isFalse);
      expect(recovered.nextRetryAt, isNull);
    },
  );
}
