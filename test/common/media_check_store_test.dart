import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/common/path.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = '7::n';

Map<String, dynamic> _wire(String mode, {bool failed = false}) {
  final health = mode == 'health';
  return {
    'name': 'n',
    'checked-at': DateTime.now().millisecondsSinceEpoch,
    'chatgpt': {
      'status': mode != 'gpt'
          ? 'skipped'
          : failed
          ? 'failed'
          : 'clean',
      if (mode == 'gpt') 'region': 'US',
    },
    'youtube': {
      'status': mode != 'youtube'
          ? 'skipped'
          : failed
          ? 'timeout'
          : 'available',
      if (mode == 'youtube') 'region': 'JP',
    },
    'https': {
      'total': health ? 3 : 0,
      'success': health && !failed ? 3 : 0,
      'delay': health && !failed ? 100 : -1,
      'values': !health
          ? null
          : failed
          ? []
          : [90, 100, 120],
    },
  };
}

MediaCheckResult _result(String mode, {int? at, bool failed = false}) {
  return MediaCheckResult.fromJson(
    _wire(mode, failed: failed),
  ).copyWith(profileId: 7, profileLabel: 'p', checkedAt: at);
}

Future<bool> _save(
  MediaCheckCacheStore store,
  String mode, {
  MediaProfileSource? source,
  int? revision,
  bool Function()? current,
  Future<bool> Function()? verify,
  List<MediaCheckResult>? results,
}) {
  return store.commit(
    source: source,
    revision: revision ?? store.revision,
    mode: mode,
    results: results ?? [_result(mode)],
    isCurrent: current ?? () => true,
    verify: verify,
  );
}

class _MirrorStore extends MediaCheckCacheStore {
  _MirrorStore() : super.isolated();
  var mirror = const MediaCheckCache(entries: {});
  var writes = 0;
  var reject = 0;
  var failRead = false;
  Completer<void>? gate;
  final entered = Completer<void>();

  @override
  Future<MediaCheckCache> loadForObservation() async {
    if (failRead) throw StateError('read failed');
    return mirror;
  }

  @override
  Future<bool> saveForObservation(MediaCheckCache cache) async {
    writes++;
    mirror = cache; // Optimistic SharedPreferences mirror, even on failure.
    if (!entered.isCompleted) entered.complete();
    if (gate != null) await gate!.future;
    if (writes <= reject) {
      if (writes.isEven) throw StateError('disk');
      return false;
    }
    return true;
  }
}

void main() {
  // Each testWidgets callback uses a different fake async zone.
  for (final fail in [false, true]) {
    final shared = _MirrorStore();
    testWidgets('release idle writer after read, failure=$fail', (
      tester,
    ) async {
      shared.failRead = fail;
      if (fail) {
        await expectLater(shared.readLatest(), throwsStateError);
      } else {
        expect((await shared.readLatest()).entries, isEmpty);
      }
    });
    testWidgets('new zone can seed after previous read, failure=$fail', (
      tester,
    ) async {
      shared.failRead = false;
      var completed = false;
      final pending = shared
          .save(const MediaCheckCache(entries: {}))
          .then((_) => completed = true);
      await tester.pump();
      expect(completed, isTrue);
      await pending;
      expect(shared.writes, 1);
    });
  }

  test('three independent modes classify valid and invalid replies', () {
    for (final mode in ['health', 'gpt', 'youtube']) {
      MediaCheckReply classify(String raw) =>
          classifyMediaCheckReply(raw, 'n', mode);
      final valid = _wire(mode);
      expect(classify(jsonEncode(valid)).kind, MediaReplyKind.success);
      final failed = classify(jsonEncode(_wire(mode, failed: true)));
      expect(failed.kind, MediaReplyKind.failure);
      expect(failed.result, isNotNull);
      final missing = classify(jsonEncode({...valid, 'error': 'no target'}));
      expect(missing.kind, MediaReplyKind.unavailable);
      expect(missing.result, isNull);
      for (final bad in [
        '',
        '{',
        '[]',
        '{"name":"n"}',
        jsonEncode({...valid, 'chatgpt': 'invalid'}),
        jsonEncode({...valid, 'youtube': null}),
        jsonEncode({...valid, 'name': 'm'}),
        jsonEncode({...valid, 'checked-at': 0}),
        jsonEncode({...valid, 'https': {}}),
        jsonEncode(_wire(mode == 'health' ? 'gpt' : 'health')),
      ]) {
        expect(classify(bad).kind, MediaReplyKind.invalid);
        expect(classify(bad).result, isNull);
      }
    }
  });

  test(
    'fixture save serializes full seeding and explicit empty reset',
    () async {
      final store = _MirrorStore()..gate = Completer<void>();
      const empty = MediaCheckCache(entries: {});
      final seeded = empty.addHealthResult(
        key: _key,
        profileId: 7,
        profileLabel: 'p',
        proxyName: 'n',
        result: _result('health'),
      );
      final seed = store.save(seeded);
      await store.entered.future;
      final read = store.readLatest();
      final old = store.revision;
      final reset = store.save(empty);
      final late = _save(store, 'youtube', revision: old);
      store.gate!.complete();
      await seed;
      expect((await read).entries[_key]!.samples, hasLength(1));
      await reset;
      expect(await late, isFalse);
      expect((await store.load()).entries, isEmpty);
      expect(store.writes, 2);
      expect(await _save(store, 'gpt'), isTrue);
    },
  );

  test('independent handles merge simultaneous modes and persist v2', () async {
    final home = await Directory.systemTemp.createTemp('media-handles-');
    AppPath.useDirectoryForTesting(home);
    addTearDown(() => home.delete(recursive: true));
    final source = (await MediaProfileSource.offline(7))!;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    for (final modes in [
      ['health', 'gpt', 'youtube'],
      ['youtube', 'gpt', 'health'],
    ]) {
      await prefs.remove(mediaCheckCacheKey);
      final handles = List.generate(3, (_) => MediaCheckCacheStore());
      final revisions = handles.map((store) => store.revision).toList();
      final pending = [
        for (var i = 0; i < modes.length; i++)
          _save(handles[i], modes[i], source: source, revision: revisions[i]),
      ];
      expect(await Future.wait(pending), everyElement(isTrue));
      final reload = MediaCheckCacheStore.isolated();
      final entry = (await reload.readLatest(source: source)).entries[_key]!;
      expect(entry.samples, hasLength(1));
      expect(entry.lastResult!.chatGPT.status, 'clean');
      expect(entry.lastResult!.youTube.status, 'available');
      expect(entry.modeTimes.keys, unorderedEquals(modes));
      final raw = jsonDecode(prefs.getString(mediaCheckCacheKey)!);
      expect(raw['version'], 2);
      final old = handles.first.revision;
      expect(
        await handles.last.clear(mode: 'youtube', keys: {_key}, source: source),
        isTrue,
      );
      expect(
        await _save(handles.first, 'health', revision: old, source: source),
        isTrue,
      );
      expect(
        await _save(handles.first, 'youtube', revision: old, source: source),
        isFalse,
      );
      final after = (await reload.readLatest(source: source)).entries[_key]!;
      expect(after.samples, hasLength(2));
      expect(after.modeTimes.keys, unorderedEquals(['health', 'gpt']));
      expect(after.lastResult!.youTube.status, 'skipped');
      expect(after.lastResult!.region, 'US');
      expect(await _save(handles.first, 'youtube', source: source), isTrue);
    }
  });

  test(
    'clear fences only the requested key and mode, even if absent',
    () async {
      final store = _MirrorStore();
      final old = store.revision;
      final clearing = store.clear(mode: 'health', keys: {_key});
      final late = _save(
        store,
        'health',
        revision: old,
        results: [_result('health'), _result('health').copyWith(profileId: 8)],
      );
      expect(await clearing, isTrue);
      expect(await late, isTrue);
      expect(await _save(store, 'gpt', revision: old), isTrue);
      final entries = (await store.load()).entries;
      expect(entries[_key]!.samples, isEmpty);
      expect(entries['8::n']!.samples, hasLength(1));
      expect(await _save(store, 'health'), isTrue);
    },
  );

  test('evicting old clear markers never revives late replies', () async {
    final store = _MirrorStore();
    final old = store.revision;
    await store.clear(
      mode: 'health',
      keys: {_key, for (var i = 0; i < maxCacheEntries; i++) '7::$i'},
    );
    expect(await _save(store, 'health', revision: old), isFalse);
    expect(await _save(store, 'gpt', revision: old), isTrue);
    expect(await _save(store, 'health'), isTrue);
  });

  test('pending write, cancellation, clear and read are serialized', () async {
    final store = _MirrorStore()..gate = Completer<void>();
    final first = _save(store, 'health');
    await store.entered.future;
    var current = true;
    final stale = _save(store, 'gpt', current: () => current);
    final clearing = store.clear(mode: 'health', keys: {_key});
    final reading = store.load();
    current = false;
    store.gate!.complete();
    expect(await first, isTrue);
    expect(await stale, isFalse);
    expect(await clearing, isTrue);
    expect((await reading).entries, isEmpty);
    expect(store.writes, 2);
  });

  test(
    'runtime recheck occurs after writer contention and before every retry',
    () async {
      final store = _MirrorStore()..gate = Completer<void>();
      final first = _save(store, 'youtube');
      await store.entered.future;
      var live = true;
      var checks = 0;
      final stale = _save(
        store,
        'health',
        verify: () async {
          checks++;
          return live;
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(checks, 0);
      live = false;
      store.gate!.complete();
      expect(await first, isTrue);
      expect(await stale, isFalse);
      expect(checks, 1);
      expect(store.writes, 1);
      store.reject = 2;
      expect(
        await _save(store, 'gpt', verify: () async => ++checks == 2),
        isFalse,
      );
      expect(checks, 3);
      expect(store.writes, 2);
      expect((await store.readLatest()).entries[_key]!.modeTimes.keys, [
        'youtube',
      ]);
    },
  );

  test(
    'bounded retries flush one batch without duplicate health samples',
    () async {
      final store = _MirrorStore()..reject = 2;
      expect(
        await _save(
          store,
          'health',
          results: [
            for (var i = 0; i < 501; i++)
              _result('health').copyWith(profileId: i),
          ],
        ),
        isTrue,
      );
      expect(store.writes, 3);
      final entries = (await store.load()).entries;
      expect(entries, hasLength(maxCacheEntries));
      expect(entries.values.every((e) => e.samples.length == 1), isTrue);
    },
  );

  test(
    'exhausted retries do not leak speculative writes into later commits',
    () async {
      final store = _MirrorStore()..reject = 3;
      expect(await _save(store, 'health'), isFalse);
      expect(store.writes, 3);
      expect(store.mirror.entries, isNotEmpty);
      expect((await store.readLatest()).entries, isEmpty);
      expect(await _save(store, 'gpt'), isTrue);
      expect(store.mirror.entries[_key]!.samples, isEmpty);
      store.reject = 7;
      expect(await store.clear(mode: 'gpt', keys: {_key}), isFalse);
      expect((await store.readLatest()).entries[_key]!.modeTimes.keys, ['gpt']);
      expect(await _save(store, 'youtube'), isTrue);
      expect(store.mirror.entries[_key]!.modeTimes.keys, ['gpt', 'youtube']);
    },
  );

  test(
    'same-mode late results preserve newest evidence and chronological cooldown',
    () async {
      final store = _MirrorStore();
      final at = DateTime.now().millisecondsSinceEpoch;
      await _save(store, 'gpt', results: [_result('gpt', at: at)]);
      expect(
        await _save(
          store,
          'gpt',
          results: [_result('gpt', at: at - 1, failed: true)],
        ),
        isFalse,
      );
      for (final offset in [2, 0, 1, 3]) {
        await _save(
          store,
          'health',
          results: [_result('health', at: at - offset, failed: offset != 3)],
        );
      }
      final entry = (await store.readLatest()).entries[_key]!;
      expect(entry.samples.map((s) => s.checkedAt), [
        at - 3,
        at - 2,
        at - 1,
        at,
      ]);
      expect(entry.lastResult!.https.success, 0);
      expect(entry.lastResult!.chatGPT.status, 'clean');
      expect(entry.observeBadStreak, 3);
      expect(entry.isObservationCoolingDown(), isTrue);
    },
  );
}
