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

  group('Batch 7 defect fixes (STAB-035 ~ STAB-038)', () {
    test('STAB-035: MediaCheckCache.purgeExpired removes expired health entries and MediaHealthStats ignores expired samples', () {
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

      expect(entry.isModeExpired('health'), isTrue);
      expect(entry.health.sampleCount, 0);
      expect(entry.health.isStableLowLatency, isFalse);

      final cache = MediaCheckCache(entries: {'1::Old-Node': entry});
      final purged = cache.purgeExpired();
      expect(purged.entries.containsKey('1::Old-Node'), isFalse);

      // Mixed entry (fresh GPT + stale health) retains GPT while pruning stale health samples.
      final now = DateTime.now().millisecondsSinceEpoch;
      final mixed = MediaCheckCacheEntry(
        key: '1::Mixed-Node',
        profileId: 1,
        profileOwner: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        profileLabel: 'Old',
        proxyName: 'Mixed-Node',
        samples: staleSamples,
        modeTimes: {'health': thirtyDaysAgo + 120000, 'gpt': now},
      );
      final mixedPurged = MediaCheckCache(entries: {'1::Mixed-Node': mixed}).purgeExpired();
      final kept = mixedPurged.entries['1::Mixed-Node']!;
      expect(kept.samples, isEmpty);
      expect(kept.modeTimes.containsKey('health'), isFalse);
      expect(kept.modeTimes.containsKey('gpt'), isTrue);
    });

    test('STAB-036: SmartAutoStopManager Android connectivity listener has debounce, concurrency guard, error handler and try/catch', () async {
      final source = await File('lib/providers/smart_auto_stop.dart').readAsString();

      final listenStart = source.indexOf('void _startListening()');
      final listenEnd = source.indexOf('Future<void> _syncNativeConfig()', listenStart);
      final listenBlock = source.substring(listenStart, listenEnd);

      final androidBranch = listenBlock.substring(
        listenBlock.indexOf('if (system.isAndroid)'),
        listenBlock.indexOf('} else {'),
      );
      expect(listenBlock, contains('onConnectivityChanged.listen'));
      expect(listenBlock, contains('onError:'));
      expect(androidBranch, contains('_debouncedAndroidReevaluate()'));

      final reevalStart = source.indexOf('Future<void> reevaluateNow()');
      final reevalEnd = source.indexOf('void _debouncedCheck()', reevalStart);
      final reevalBlock = source.substring(reevalStart, reevalEnd);

      expect(reevalBlock, contains('_reevaluatingFuture'));
      expect(reevalBlock, contains('try {'));
    });

    test('STAB-037: putProfileDisabledRule writes RuleScene.disabled, and override restore wipes empty sets and snapshots', () async {
      final db = Database(NativeDatabase.memory());
      addTearDown(db.close);

      const profile = Profile(
        id: 20,
        label: 'SubB',
        url: 'https://example.com/b.yaml',
        autoUpdateDuration: defaultUpdateDuration,
      );
      await db.into(db.profiles).insert(profile.toCompanion());

      // Part A: putProfileDisabledRule inserts scene=RuleScene.disabled.
      final rule = Rule.parse('DOMAIN,disabled.example.com,DIRECT', id: 201);
      await db.rulesDao.putProfileDisabledRule(20, rule);

      final disabledRules = await db.rulesDao.queryProfileDisabledRules(20).get();
      final addedRules = await db.rulesDao.queryProfileAddedRules(20).get();
      expect(disabledRules.map((r) => r.id), contains(201));
      expect(addedRules, isEmpty);

      // Part B: restore(..., isOverride: true) with empty lists wipes existing rows and snapshots.
      await db.putProfileSnapshotIfExists(
        profileId: 20,
        groups: const [],
        profileFingerprint: 'fp-old',
      );
      await db.restore(
        const [],
        const [],
        const [],
        const [],
        const [],
        isOverride: true,
      );
      expect(await db.profilesDao.query().get(), isEmpty);
      expect(await db.rulesDao.queryAllRules(), isEmpty);
      expect(await db.proxyGroupsSnapshotsDao.getSnapshot(20), isNull);

      // Part C: restoreProfilesOnly(..., isOverride: true) restores rules even when links is empty
      // and deletes stale proxyGroupsSnapshots.
      await db.into(db.profiles).insert(profile.toCompanion());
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
      expect(allRules.map((r) => r.id), contains(301));
      expect(await db.proxyGroupsSnapshotsDao.getSnapshot(20), isNull);
    });

    test('STAB-038: Preferences.getConfig returns null on malformed persisted Config JSON and retries after init failure', () async {
      SharedPreferences.setMockInitialValues({
        configKey: '{"themeProps":"corrupted-not-a-map"}',
      });
      final prefs = Preferences();

      final map = await prefs.getConfigMap();
      expect(map, isNotNull);
      expect(await prefs.getConfig(), isNull);

      var attempts = 0;
      final retryPrefs = Preferences.test(() async {
        attempts++;
        if (attempts == 1) {
          throw StateError('transient storage error');
        }
        return SharedPreferences.getInstance();
      });

      expect(await retryPrefs.isInit, isFalse);
      expect(await retryPrefs.isInit, isTrue);
      expect(attempts, 2);
    });
  });
}
