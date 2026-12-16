import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const profile = Profile(
    id: 7,
    label: 'Daily',
    url: 'https://a.invalid/private',
    autoUpdateDuration: Duration(hours: 24),
  );
  const key = '7::same';
  late Directory home;
  late File target;
  late Database db;
  late SharedPreferences prefs;
  late MediaProfileSource initial;
  final store = MediaCheckCacheStore();

  setUpAll(() async {
    home = await Directory.systemTemp.createTemp('media-source-');
    AppPath.useDirectoryForTesting(home);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    target = File(p.join(home.path, 'profiles', '7.yaml'));
    await target.parent.create();
  });
  tearDownAll(() async => home.delete(recursive: true));
  setUp(() async {
    await prefs.remove(mediaCheckCacheKey);
    db = Database(NativeDatabase.memory());
    await db.into(db.profiles).insert(profile.toCompanion());
    await target.writeAsString('original');
    await invalidateProfileOwner(home.path, 7);
    initial = (await MediaProfileSource.offline(7))!;
  });
  tearDown(() => db.close());

  Future<void> publish({required bool replace}) async {
    final bytes = Uint8List.fromList('new endpoint'.codeUnits);
    final staged = await stageProfileFile(
      targetPath: target.path,
      bytes: bytes,
      validate: (_) async => '',
    );
    try {
      final token = profileSourceMutationOwner.begin(7);
      await profileSourceMutationOwner.commit(token, () async {
        await commitProfileSource(
          db: db,
          target: target,
          staged: staged,
          bytes: bytes,
          input: replace
              ? profile.copyWith(url: 'https://b.invalid/private')
              : profile,
          original: profile,
          edit: replace,
        );
      });
    } finally {
      await staged.dispose();
    }
  }

  Future<MediaProbeOutcome> probe(
    MediaProfileSource source,
    String mode, {
    bool failHealth = false,
    Future<bool> Function()? verify,
    Future<void> Function()? duringProbe,
  }) => runMediaProbeBatch(
    profileId: 7,
    source: source,
    profileLabel: profile.label,
    mode: mode,
    proxyNames: ['same'],
    observe: mode == 'health',
    cacheStore: store,
    revision: store.revision,
    stats: MediaProbeStats(),
    readWorkerCount: (_) async => 1,
    isCurrent: () => true,
    verify: verify ?? () async => true,
    check: (name) async {
      await duringProbe?.call();
      final health = mode == 'health';
      final ok = health && !failHealth;
      return jsonEncode({
        'name': name,
        'checked-at': DateTime.now().millisecondsSinceEpoch,
        'chatgpt': {'status': mode == 'gpt' ? 'clean' : 'skipped'},
        'youtube': {'status': mode == 'youtube' ? 'available' : 'skipped'},
        'https': {
          'total': health ? 3 : 0,
          'success': ok ? 3 : 0,
          'delay': ok ? 20 : -1,
          if (health) 'values': ok ? [10, 20, 30] : [],
        },
      });
    },
  );

  Future<void> seed() async {
    for (final mode in ['gpt', 'youtube']) {
      expect((await probe(initial, mode)).success, isTrue);
    }
    for (var i = 0; i < 3; i++) {
      expect(
        (await probe(initial, 'health', failHealth: true)).skipReason,
        isNull,
      );
    }
    expect((await probe(initial, 'health')).skipReason, 'allCoolingDown');
    final raw = prefs.getString(mediaCheckCacheKey)!;
    expect(raw, contains(initial.owner));
    expect(raw, isNot(contains('https://')));
  }

  Future<void> expectCleanLifetime() async {
    expect(await MediaProfileSource.runtime(7, initial.owner), isNull);
    expect((await store.load(source: initial)).entries, isEmpty);
    final next = (await MediaProfileSource.offline(7))!;
    expect(next.matches(initial), isFalse);
    expect((await store.load(source: next)).entries, isEmpty);
    expect((await probe(next, 'health')).success, isTrue);
    final entry = (await MediaCheckCacheStore().readLatest(
      source: next,
    )).entries[key]!;
    expect(entry.modeTimes.keys, ['health']);
    expect(entry.samples, hasLength(1));
    expect(entry.isObservationCoolingDown(), isFalse);
    expect(prefs.getString(mediaCheckCacheKey), isNot(contains(initial.owner)));
  }

  test(
    'same URL retains names, changed URL isolates all modes and cooldown',
    () async {
      await seed();
      await publish(replace: false);
      final runtime = (await MediaProfileSource.runtime(7, initial.owner))!;
      expect(runtime.matches(initial), isTrue);
      final entry = (await store.readLatest(source: runtime)).entries[key]!;
      expect(
        entry.modeTimes.keys,
        unorderedEquals(['gpt', 'youtube', 'health']),
      );
      expect(entry.isObservationCoolingDown(), isTrue);
      await publish(replace: true);
      await expectCleanLifetime();
    },
  );

  test(
    'restoring the same ID and URL invalidates offline and runtime history',
    () async {
      await seed();
      await RestoreService(
        database: db,
        paths: RestorePaths(
          profilesDirectory: target.parent.path,
          scriptsDirectory: p.join(home.path, 'scripts'),
        ),
      ).restore(
        RestoreBundle(
          sourceFormat: BackupSourceFormat.workerUnifiedV1,
          profiles: [profile],
          files: [
            StagedRestoreFile(
              relativePath: 'profiles/7.yaml',
              bytes: Uint8List.fromList('restored endpoint'.codeUnits),
            ),
          ],
        ),
      );
      await expectCleanLifetime();
    },
  );

  test(
    'a late reply cannot transfer to a replacement under the same ID',
    () async {
      final outcome = await probe(
        initial,
        'gpt',
        duringProbe: () => publish(replace: true),
      );
      expect(outcome.success, isFalse);
      expect(prefs.getString(mediaCheckCacheKey), isNull);
    },
  );

  final largeClear = {key, for (var i = 0; i < maxCacheEntries; i++) '7::$i'};

  Future<bool> finishGpt(MediaProfileSource source, int revision) =>
      store.commit(
        source: source,
        revision: revision,
        mode: 'gpt',
        isCurrent: () => true,
        results: [
          MediaCheckResult.fromJson({
            'name': 'same',
            'profile-id': source.profileId,
            'chatgpt': {'status': 'clean'},
          }),
        ],
      );

  test(
    'stale 501-key clear cannot fence a new owner’s running GPT batch',
    () async {
      await publish(replace: true);
      final next = (await MediaProfileSource.offline(7))!;
      final started = store.revision;
      final stale = store.clear(source: initial, mode: 'gpt', keys: largeClear);
      final reply = finishGpt(next, started);
      expect(await stale, isFalse);
      expect(await reply, isTrue);
      expect(
        (await store.load(source: next)).entries[key]!.profileOwner,
        next.owner,
      );
    },
  );

  test('queued large clear fences prior batches only for its source', () async {
    await db
        .into(db.profiles)
        .insert(profile.copyWith(id: 8, label: 'Other').toCompanion());
    final other = (await MediaProfileSource.offline(8))!;
    final old = store.revision;
    final release = Completer<void>();
    final gate = profileSourceMutationOwner.readCommitted(
      7,
      () => release.future,
    );
    final clearing = store.clear(
      source: initial,
      mode: 'gpt',
      keys: largeClear,
    );
    final fresh = store.revision;
    final stale = finishGpt(initial, old);
    final unaffected = finishGpt(other, old);
    final newBatch = finishGpt(initial, fresh);
    release.complete();
    await gate;
    expect(await clearing, isTrue);
    expect(await stale, isFalse);
    expect(await unaffected, isTrue);
    expect(await newBatch, isTrue);
    expect((await store.load(source: initial)).entries, contains(key));
    expect((await store.load(source: other)).entries, contains('8::same'));
  });

  test('queued read, retry and clear recheck their frozen owner', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final writing = probe(
      initial,
      'youtube',
      verify: () async {
        entered.complete();
        await release.future;
        return true;
      },
    );
    await entered.future;
    final reading = store.load(source: initial);
    await publish(replace: true);
    final next = (await MediaProfileSource.offline(7))!;
    final newer = probe(next, 'gpt');
    final clearing = store.clear(source: initial, mode: 'gpt', keys: {key});
    release.complete();
    expect((await writing).success, isFalse);
    expect((await reading).entries, isEmpty);
    expect((await newer).success, isTrue);
    expect(await clearing, isFalse);
    expect((await store.load(source: next)).entries[key]!.modeTimes.keys, [
      'gpt',
    ]);
    expect(
      await store.clear(source: initial, mode: 'gpt', keys: {key}),
      isFalse,
    );
    expect((await store.load(source: next)).entries, contains(key));
  });

  test(
    'bad, missing or unsettled markers cannot authorize old records',
    () async {
      expect((await probe(initial, 'gpt')).success, isTrue);
      final marker = profileOwnerFile(home.path, 7);
      final raw = prefs.getString(mediaCheckCacheKey);
      final pending = Directory(p.join(home.path, '.restore-pending'));
      await pending.create();
      expect(await MediaProfileSource.runtime(7, initial.owner), isNull);
      expect((await store.load(source: initial)).entries, isEmpty);
      await pending.delete();
      await marker.writeAsString('bad');
      expect(await MediaProfileSource.runtime(7, 'bad'), isNull);
      expect(await MediaProfileSource.runtime(7, null), isNull);
      expect((await store.load(source: initial)).entries, isEmpty);
      expect(
        await store.clear(mode: 'gpt', keys: {key}, source: initial),
        isFalse,
      );
      await marker.delete();
      expect(await MediaProfileSource.runtime(7, initial.owner), isNull);
      expect(await marker.exists(), isFalse);
      expect(prefs.getString(mediaCheckCacheKey), raw);
    },
  );
}
