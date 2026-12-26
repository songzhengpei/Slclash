import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/network_matcher.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 7 baseline — matcher, health cache & database invariants', () {
    test('NetworkMatcher validates and matches exact IPv4 and CIDR rules', () {
      expect(NetworkMatcher.isValidInput('192.168.1.0/24'), isTrue);
      expect(NetworkMatcher.isValidInput('192.168.1.10'), isTrue);
      expect(NetworkMatcher.isValidInput('192.168.1.0/08'), isFalse);
      expect(NetworkMatcher.isValidInput('192.168.1.0/33'), isFalse);
      expect(
        NetworkMatcher.matches('192.168.1.42', const ['192.168.1.0/24']),
        isTrue,
      );
      expect(
        NetworkMatcher.matches('10.0.0.1', const ['192.168.1.0/24']),
        isFalse,
      );
    });

    test('MediaCheckCacheEntry enters 24h cooldown after 3 consecutive bad health samples', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      var entry = const MediaCheckCacheEntry(
        key: '1::HK-01',
        profileId: 1,
        profileOwner: 'deadbeefdeadbeefdeadbeefdeadbeef',
        profileLabel: 'Test',
        proxyName: 'HK-01',
        samples: [],
      );
      for (var i = 0; i < observeConsecutiveBadLimit; i++) {
        entry = entry.addHealthResult(
          MediaCheckResult(
            name: 'HK-01',
            chatGPT: const MediaCheckItem(status: 'skipped'),
            youTube: const MediaCheckItem(status: 'skipped'),
            https: const MediaHTTPSResult(delay: -1, success: 0, total: 3),
            region: '',
            score: 0,
            checkedAt: now + i * 1000,
          ),
        );
      }
      expect(entry.observeBadStreak, observeConsecutiveBadLimit);
      expect(entry.isObservationCoolingDown(DateTime.fromMillisecondsSinceEpoch(now + 5000)), isTrue);
    });

    test('Database deleteProfileLifetime removes profile, links, groups and snapshots atomically', () async {
      final db = Database(NativeDatabase.memory());
      addTearDown(db.close);

      const profile = Profile(
        id: 10,
        label: 'SubA',
        url: 'https://example.com/a.yaml',
        autoUpdateDuration: defaultUpdateDuration,
      );
      await db.into(db.profiles).insert(profile.toCompanion());
      await db.rulesDao.putProfileAddedRule(
        10,
        Rule.parse('DOMAIN,a.com,DIRECT', id: 101),
      );
      await db.putProfileSnapshotIfExists(
        profileId: 10,
        groups: const [],
        profileFingerprint: 'fp-1',
      );

      await db.deleteProfileLifetime(10);

      expect(await db.profilesDao.query().get(), isEmpty);
      expect(await db.rulesDao.queryProfileAddedRules(10).get(), isEmpty);
      expect(await db.proxyGroupsSnapshotsDao.getSnapshot(10), isNull);
    });
  });

  group('Batch 7 defect reproductions (STAB-035 ~ STAB-038)', () {
    test('STAB-035: MediaCheckCache.purgeExpired never removes expired health entries and retains 30-day-old stable scores', () {
      final thirtyDaysAgo = DateTime.now()
          .subtract(const Duration(days: 30))
          .millisecondsSinceEpoch;
      final staleSamples = [
        MediaHealthSample(
          checkedAt: thirtyDaysAgo,
          delay: 80,
          green: true,
          chatGPT: true,
        ),
        MediaHealthSample(
          checkedAt: thirtyDaysAgo + 60000,
          delay: 90,
          green: true,
          chatGPT: true,
        ),
        MediaHealthSample(
          checkedAt: thirtyDaysAgo + 120000,
          delay: 85,
          green: true,
          chatGPT: true,
        ),
      ];
      final entry = MediaCheckCacheEntry(
        key: '1::Old-Node',
        profileId: 1,
        profileOwner: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        profileLabel: 'Old',
        proxyName: 'Old-Node',
        samples: staleSamples,
        modeTimes: {'health': thirtyDaysAgo + 120000},
      );

      // The health mode itself is already expired (> 7d TTL).
      expect(entry.isModeExpired('health'), isTrue);

      final cache = MediaCheckCache(entries: {'1::Old-Node': entry});
      final purged = cache.purgeExpired();

      // Bug: purgeExpired() requires e.samples.isEmpty without pruning old samples,
      // so expired health entries are NEVER purged and still compute as stable!
      expect(purged.entries.containsKey('1::Old-Node'), isTrue);
      expect(purged.entries['1::Old-Node']!.health.isStableLowLatency, isTrue);
    });

    test('STAB-036: SmartAutoStopManager Android connectivity listener lacks debounce, concurrency guard, error handler and try/catch', () async {
      final source = await File('lib/providers/smart_auto_stop.dart').readAsString();

      // Verify the onConnectivityChanged listener invokes unawaited(reevaluateNow())
      // directly on Android without debounce, without onError, and without try/catch.
      final listenStart = source.indexOf('void _startListening()');
      final listenEnd = source.indexOf('Future<void> _syncNativeConfig()', listenStart);
      final listenBlock = source.substring(listenStart, listenEnd);

      final androidBranch = listenBlock.substring(
        listenBlock.indexOf('if (system.isAndroid)'),
        listenBlock.indexOf('} else {'),
      );
      expect(listenBlock, contains('onConnectivityChanged.listen'));
      expect(listenBlock, isNot(contains('onError:')));
      expect(androidBranch, contains('unawaited(reevaluateNow())'));
      expect(androidBranch, isNot(contains('_debounced')));

      final reevalStart = source.indexOf('Future<void> reevaluateNow()');
      final reevalEnd = source.indexOf('void _debouncedCheck()', reevalStart);
      final reevalBlock = source.substring(reevalStart, reevalEnd);

      // Bug: reevaluateNow() on Android has no _checking/in-flight guard and no try/catch.
      expect(reevalBlock, isNot(contains('try {')));
      expect(reevalBlock, isNot(contains('_checking')));
    });

    test('STAB-037: putProfileDisabledRule writes RuleScene.added instead of disabled, and override restore skips empty wipe', () async {
      final db = Database(NativeDatabase.memory());
      addTearDown(db.close);

      const profile = Profile(
        id: 20,
        label: 'SubB',
        url: 'https://example.com/b.yaml',
        autoUpdateDuration: defaultUpdateDuration,
      );
      await db.into(db.profiles).insert(profile.toCompanion());

      // Part A: putProfileDisabledRule mistakenly inserts scene=RuleScene.added!
      final rule = Rule.parse('DOMAIN,disabled.example.com,DIRECT', id: 201);
      await db.rulesDao.putProfileDisabledRule(20, rule);

      final disabledRules = await db.rulesDao.queryProfileDisabledRules(20).get();
      final addedRules = await db.rulesDao.queryProfileAddedRules(20).get();
      expect(disabledRules, isEmpty);
      expect(addedRules.map((r) => r.id), contains(201));

      // Part B: restore(..., isOverride: true) with empty lists leaves existing rows untouched.
      await db.restore(
        const [],
        const [],
        const [],
        const [],
        const [],
        isOverride: true,
      );
      expect(await db.profilesDao.query().get(), hasLength(1));

      // Part C: restoreProfilesOnly(..., isOverride: true) drops rules when links is empty
      // and does not delete proxyGroupsSnapshots.
      await db.putProfileSnapshotIfExists(
        profileId: 20,
        groups: const [],
        profileFingerprint: 'fp-old',
      );
      const replacementProfile = Profile(
        id: 21,
        label: 'SubC',
        url: 'https://example.com/c.yaml',
        autoUpdateDuration: defaultUpdateDuration,
      );
      await db.restoreProfilesOnly(
        [replacementProfile],
        rules: [Rule.parse('DOMAIN,only-rule.com,DIRECT', id: 301)],
        links: const [],
        isOverride: true,
      );
      final allRules = await db.rulesDao.queryAllRules();
      expect(allRules.map((r) => r.id), isNot(contains(301)));
      // Old snapshot for removed profile 20 is still left behind by restoreProfilesOnly.
      expect(await db.proxyGroupsSnapshotsDao.getSnapshot(20), isNotNull);
    });

    test('STAB-038: Preferences.getConfig throws on malformed persisted Config JSON instead of returning null, and init failure locks Completer to null', () async {
      // Valid JSON syntax, but invalid schema value for Config.fromJson.
      SharedPreferences.setMockInitialValues({
        configKey: '{"themeProps":"corrupted-not-a-map"}',
      });
      final prefs = Preferences();

      // getConfigMap() succeeds because JSON syntax is valid.
      final map = await prefs.getConfigMap();
      expect(map, isNotNull);

      // Bug: getConfig() calls Config.fromJson(configMap) without try/catch, throwing TypeError!
      await expectLater(() => prefs.getConfig(), throwsA(isA<TypeError>()));

      // Also verify source contract: Preferences._internal permanently completes
      // sharedPreferencesCompleter with null on startup error without retry.
      final source = await File('lib/common/preferences.dart').readAsString();
      expect(
        source,
        contains('.onError((_, _) => sharedPreferencesCompleter.complete(null))'),
      );
    });
  });
}
