import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/providers/health_observation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store extends MediaCheckCacheStore {
  _Store() : super.isolated();
  var cache = const MediaCheckCache(entries: {});
  var writes = 0;
  bool writable = true;
  bool throwOnWrite = false;

  @override
  Future<MediaCheckCache> loadForObservation() async => cache;

  @override
  Future<bool> saveForObservation(MediaCheckCache next) async {
    writes++;
    if (throwOnWrite) throw StateError('write failed');
    if (writable) cache = next;
    return writable;
  }
}

String _reply(String name, List<int> values, {Map<String, dynamic>? extra}) {
  return jsonEncode({
    'name': name,
    'checked-at': DateTime.now().millisecondsSinceEpoch,
    'chatgpt': {'status': 'skipped'},
    'youtube': {'status': 'skipped'},
    'https': {
      'delay': values.isEmpty ? -1 : values[values.length ~/ 2],
      'total': 3,
      'success': values.length,
      'values': values,
      if (values.length < 3) 'error': 'request timed out',
    },
    'score': 0,
    ...?extra,
  });
}

void main() {
  late _Store store;
  setUp(() => store = _Store());

  Future<({bool success, String? skipReason})> run(
    Future<String> Function(String) check, {
    List<String> names = const ['a'],
    bool Function()? isCurrent,
    MediaCheckCacheStore? storage,
    MediaProfileSource? source,
    int? intervalMinutes,
    DateTime? now,
  }) {
    return runHealthObservationBatch(
      source: source,
      profileId: 1,
      profileLabel: 'profile',
      proxyNames: names,
      cacheStore: storage ?? store,
      readWorkerCount: (count) async => count,
      isCurrent: isCurrent ?? () => true,
      check: check,
      intervalMinutes: intervalMinutes,
      now: now,
    );
  }

  test(
    'retry clock uses confirmed reachability and storage outcomes',
    () async {
      var now = DateTime.utc(2026);
      Future<void> advance(
        Future<String> Function(String) check,
        int minutes, {
        List<String> names = const ['a'],
      }) async {
        final outcome = await run(check, names: names);
        final next = nextHealthObservationAt(
          now: now,
          success: outcome.success,
          skipReason: outcome.skipReason,
          intervalMinutes: 40,
        );
        expect(next.difference(now), Duration(minutes: minutes));
        now = next;
      }

      for (var i = 0; i < 3; i++) {
        await advance((_) async => '', 2);
      }
      expect(store.cache.entries, isEmpty);
      await advance(
        (name) async => name == 'b' ? _reply(name, [12]) : '',
        40,
        names: ['a', 'b'],
      );
      for (var i = 0; i < 3; i++) {
        await advance((name) async => _reply(name, []), 2);
      }
      await advance((_) async => fail('cooldown must not dispatch'), 40);
      store.writable = false;
      await advance((name) async => _reply(name, [8]), 40, names: ['c']);
      expect(store.cache.entries.containsKey('1::c'), isFalse);
    },
  );

  test('three empty replies neither succeed nor cool a healthy node', () async {
    await run((name) async => _reply(name, [1, 2, 3]));
    for (var i = 0; i < 3; i++) {
      expect(await run((_) async => ''), (
        success: false,
        skipReason: 'noValidSamples',
      ));
    }
    expect(store.writes, 1);
    final entry = store.cache.entries['1::a']!;
    expect(entry.samples, hasLength(1));
    expect(entry.observeBadStreak, 0);
    expect(entry.isObservationCoolingDown(), isFalse);
  });

  test(
    'three genuine failures are saved and cooldown skips all work',
    () async {
      for (var i = 0; i < 3; i++) {
        expect(await run((name) async => _reply(name, [])), (
          success: false,
          skipReason: null,
        ));
      }
      final entry = store.cache.entries['1::a']!;
      expect(entry.observeBadStreak, 3);
      expect(entry.isObservationCoolingDown(), isTrue);
      expect(
        entry.observeCooldownUntil - entry.samples.last.checkedAt,
        const Duration(hours: 24).inMilliseconds,
      );
      var checks = 0;
      final outcome = await run((_) async {
        checks++;
        return '';
      });
      expect(outcome, (success: false, skipReason: 'allCoolingDown'));
      expect(checks, 0);
      expect(store.writes, 3);
    },
  );

  test('slow and partial probes retain independent quality scoring', () async {
    for (var i = 0; i < 3; i++) {
      final outcome = await run(
        (name) async => _reply(name, [1501, 1502, 1600]),
      );
      expect(outcome.success, isTrue);
    }
    expect(store.cache.entries['1::a']!.isObservationCoolingDown(), isTrue);
    for (final values in [
      [70],
      [70, 80],
    ]) {
      final result = await run(
        (name) async => _reply(name, values),
        names: ['b'],
      );
      expect(result.success, isTrue);
      expect(store.cache.entries['1::b']!.samples.last.green, isFalse);
    }
    expect(store.cache.entries['1::b']!.observeBadStreak, 2);
  });

  test('only matching completed probes contribute to a mixed batch', () async {
    final invalid = [
      'not json',
      '{}',
      _reply('other', []),
      _reply('3', [], extra: {'error': 'proxy not found'}),
      _reply(
        '4',
        [],
        extra: {
          'chatgpt': {'status': 'failed'},
        },
      ),
      _reply('5', [23, 0, 55]),
      _reply('6', [70, 50, 60]),
      _reply('7', [], extra: {'checked-at': null}),
      _reply(
        '8',
        [],
        extra: {
          'https': {'delay': -1, 'total': 3, 'success': 0, 'values': null},
        },
      ),
      _reply(
        '9',
        [],
        extra: {
          'https': {
            'delay': 99,
            'total': 3,
            'success': 2,
            'values': [10, 20],
          },
        },
      ),
      _reply('10', [65536]),
      _reply('11', [1, 2, 3], extra: {'checked-at': 8640000000000001}),
    ];
    final result = await run(
      (name) async => switch (name) {
        'timeout' => throw TimeoutException('transport timeout'),
        'offline' => throw StateError('disconnected'),
        'valid' => _reply(name, [20, 30, 40]),
        _ => invalid[int.parse(name)],
      },
      names: [
        for (var i = 0; i < invalid.length; i++) '$i',
        'timeout',
        'offline',
        'valid',
      ],
    );
    expect(result.success, isTrue);
    expect(store.cache.entries.keys, ['1::valid']);
  });

  test('write rejection and exception do not confirm observation', () async {
    store.writable = false;
    for (final throwOnWrite in [false, true]) {
      store.throwOnWrite = throwOnWrite;
      expect(await run((name) async => _reply(name, [1, 2, 3])), (
        success: false,
        skipReason: 'cacheWriteFailed',
      ));
    }
    expect(store.cache.entries, isEmpty);
  });

  test('discard late replies when the observed profile changes', () async {
    var current = true;
    final result = await run((name) async {
      current = false;
      return _reply(name, [1, 2, 3]);
    }, isCurrent: () => current);
    expect(result, (success: false, skipReason: 'profileChanged'));
    expect(store.writes, 0);
  });

  test(
    'unreadable cache is preserved but unowned v2 samples cannot migrate',
    () async {
      final home = await Directory.systemTemp.createTemp('media-legacy-');
      AppPath.useDirectoryForTesting(home);
      addTearDown(() => home.delete(recursive: true));
      final source = (await MediaProfileSource.offline(1))!;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final realStore = MediaCheckCacheStore();
      var checks = 0;
      Future<String> check(String name) async {
        checks++;
        return _reply(name, [1, 2, 3]);
      }

      for (final raw in ['{', '{}', '{"version":2,"entries":{"bad":null}}']) {
        await prefs.setString(mediaCheckCacheKey, raw);
        expect(await run(check, storage: realStore, source: source), (
          success: false,
          skipReason: 'cacheReadFailed',
        ));
        expect(prefs.getString(mediaCheckCacheKey), raw);
      }
      expect(checks, 0);
      await prefs.setString(
        mediaCheckCacheKey,
        jsonEncode({
          'version': 2,
          'entries': {
            '1::a': {
              'key': '1::a',
              'profile-id': 1,
              'proxy-name': 'a',
              'mode-times': {'gpt': DateTime.now().millisecondsSinceEpoch},
            },
          },
        }),
      );
      expect((await realStore.load(source: source)).entries, isEmpty);
      expect(
        (await run(check, storage: realStore, source: source)).success,
        isTrue,
      );
      final entry = (await realStore.load(source: source)).entries['1::a']!;
      expect(entry.modeTimes.keys, ['health']);
      expect(entry.profileOwner, source.owner);
    },
  );

  test(
    'skips nodes with fresh health cache within intervalMinutes and treats future timestamps as due',
    () async {
      final now = DateTime.utc(2026, 1, 1, 12);
      store.cache = MediaCheckCache(
        entries: {
          '1::fresh': MediaCheckCacheEntry(
            key: '1::fresh',
            profileId: 1,
            profileLabel: 'profile',
            proxyName: 'fresh',
            samples: const [],
            modeTimes: {
              'health': now
                  .subtract(const Duration(minutes: 10))
                  .millisecondsSinceEpoch,
            },
          ),
          '1::stale': MediaCheckCacheEntry(
            key: '1::stale',
            profileId: 1,
            profileLabel: 'profile',
            proxyName: 'stale',
            samples: const [],
            modeTimes: {
              'health': now
                  .subtract(const Duration(minutes: 60))
                  .millisecondsSinceEpoch,
            },
          ),
          '1::future': MediaCheckCacheEntry(
            key: '1::future',
            profileId: 1,
            profileLabel: 'profile',
            proxyName: 'future',
            samples: const [],
            modeTimes: {
              'health': now
                  .add(const Duration(minutes: 10))
                  .millisecondsSinceEpoch,
            },
          ),
        },
      );
      final checked = <String>[];
      final outcome = await run(
        (name) async {
          checked.add(name);
          return _reply(name, [20, 30, 40]);
        },
        names: const ['fresh', 'stale', 'future', 'uncached'],
        intervalMinutes: 60,
        now: now,
      );
      expect(outcome, (success: true, skipReason: null));
      expect(checked, unorderedEquals(['stale', 'future', 'uncached']));

      // When every node is within the freshness window, skip cleanly without probing.
      final allFresh = await run(
        (_) async => fail('fresh node must not be probed'),
        names: const ['fresh'],
        intervalMinutes: 60,
        now: now,
      );
      expect(allFresh, (success: false, skipReason: 'allCoolingDown'));
    },
  );
}
