import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/services/backup/worker_v1_parser.dart';
import 'package:fl_clash/services/unified_backup_export/exporter.dart';
import 'package:fl_clash/services/unified_backup_export/identity.dart';
import 'package:fl_clash/services/unified_backup_export/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

const _source = 'https://source.example/sub?token=Case';
const _yaml =
    'proxies:\n  - name: node\n    type: direct\n'
    'proxy-groups:\n  - name: select\n    type: select\n    proxies: [node]\n'
    'rules:\n  - MATCH,REJECT\n';
const _profile = Profile(
  id: 71,
  label: 'Same',
  url: _source,
  autoUpdateDuration: Duration(hours: 1),
  overwriteType: OverwriteType.script,
  scriptId: 9,
  selectedMap: {'select': 'node'},
);
final _script = Script(
  id: 9,
  label: 'private script',
  lastUpdateTime: DateTime.utc(2026),
);
const _rule = Rule(id: 11, content: 'private.example', ruleTarget: 'DIRECT');
const _group = ProxyGroup(
  id: 13,
  profileId: 73,
  name: 'local policy',
  type: GroupType.Selector,
  proxies: ['DIRECT'],
);

Uint8List _worker(List<Profile> rows, {Uint8List? trusted}) =>
    const UnifiedV1Exporter().build(
      UnifiedExportInput(
        profiles: [
          for (final row in rows)
            UnifiedExportProfile(
              androidId: row.id,
              name: row.label,
              sourceUrl: row.url,
              yaml: Uint8List.fromList(utf8.encode(_yaml)),
              updated: 1700000000,
              autoUpdate: false,
              updateIntervalMinutes: 37,
              localFile: row.url.isEmpty,
            ),
        ],
        currentAndroidId: rows.first.id,
        generatorVersion: '1.0.0',
        trustedArchive: trusted,
      ),
    );

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach(
    (name, content) => archive.addFile(ArchiveFile.string(name, content)),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _verge(String url) => _zip({
  'config.yaml': '{}',
  'verge.yaml': '{}',
  'profiles.yaml':
      '''
current: R00000047
items:
  - uid: R00000047
    type: remote
    name: Same
    file: R00000047.yaml
    url: "$url"
''',
  'profiles/R00000047.yaml': _yaml,
});

Uint8List _v2({String script = 'private code', String url = _source}) => _zip({
  'metadata.json': jsonEncode({
    'backupType': 'profiles_only_v2',
    'currentProfileId': 71,
    'profiles': [_profile.copyWith(url: url).toJson()],
    'scripts': [_script.toJson()],
    'rules': [_rule.toJson()],
    'links': [
      {'ruleId': 11, 'profileId': 71, 'scene': 'added', 'order': 'a'},
    ],
    'proxyGroups': <Object>[],
  }),
  'profiles/71.yaml': _yaml,
  'scripts/9.js': script,
});

void main() {
  late Directory dir;
  late Database db;
  late RestorePaths paths;
  late UnifiedBackupService service;
  late File scriptFile;
  File profileFile(int id) => File(p.join(paths.profilesDirectory, '$id.yaml'));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('restore-associations-');
    db = Database(NativeDatabase.memory());
    paths = RestorePaths(
      profilesDirectory: p.join(dir.path, 'profiles'),
      scriptsDirectory: p.join(dir.path, 'scripts'),
      workerUnifiedArchivePath: p.join(
        dir.path,
        'unified-backup',
        'worker-v1.zip',
      ),
    );
    service = UnifiedBackupService(database: db, paths: paths);
    scriptFile = File(p.join(paths.scriptsDirectory, '9.js'));
    await scriptFile.parent.create(recursive: true);
    await scriptFile.writeAsString('private code');
    await profileFile(71).parent.create(recursive: true);
    await profileFile(71).writeAsString(_yaml);
    await db.restore(
      [
        _profile,
        _profile.copyWith(
          id: 72,
          url: '$_source-2',
          overwriteType: OverwriteType.standard,
          scriptId: null,
        ),
        _profile.copyWith(
          id: 73,
          url: '$_source-3',
          overwriteType: OverwriteType.custom,
          scriptId: null,
        ),
      ],
      [_script],
      [_rule],
      const [
        ProfileRuleLink(
          profileId: 71,
          ruleId: 11,
          scene: RuleScene.added,
          order: 'a',
        ),
        ProfileRuleLink(
          profileId: 72,
          ruleId: 11,
          scene: RuleScene.added,
          order: 'a',
        ),
        ProfileRuleLink(
          profileId: 73,
          ruleId: 11,
          scene: RuleScene.custom,
          order: 'a',
        ),
      ],
      [_group],
      isOverride: true,
    );
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  // Use the same lookups as setupState, including profile-scoped rules.
  Future<void> expectScript(Profile profile) async {
    expect(profile.overwriteType, OverwriteType.script);
    final script = await db.scriptsDao.get(profile.scriptId!).getSingle();
    expect(script.id, 9);
    expect(await scriptFile.readAsString(), 'private code');
    expect(profile.selectedMap, _profile.selectedMap);
  }

  for (final mode in ['local', 'remote', 'mixed']) {
    test(
      're-export persisted trusted $mode baseline and import it again',
      () async {
        final rows = await db.profilesDao.query().get();
        final selected = [
          mode == 'remote'
              ? rows.first
              : rows.first.copyWith(url: '', autoUpdate: false),
          if (mode == 'mixed') rows[1],
        ];
        await db.restoreProfilesOnly(selected, isOverride: true);
        var trusted = await File(
          p.join('test', 'fixtures', 'worker-client-policy-roundtrip-v1.zip'),
        ).readAsBytes();
        for (var round = 0; round < 2; round++) {
          final current = await db.profilesDao.query().get();
          final bytes = _worker(current, trusted: trusted);
          final result = await service.restoreBytes(bytes, override: true);
          expect(result.currentProfileId, 71);
          final restored = await db.profilesDao.query().get();
          await expectScript(restored.first);
          expect(
            restored.map((row) => row.url),
            selected.map((row) => row.url),
          );
          trusted = await File(paths.workerUnifiedArchivePath!).readAsBytes();
          expect(trusted, bytes);
          final package = const WorkerV1Parser().parse(trusted);
          final config = utf8.decode(package.files['config.yaml']!);
          expect(config, contains('/fixed-token'));
          expect(config, isNot(contains('token=Case')));
          expect(
            package.manifest.airports.first['profileUid'],
            deriveUnifiedIdentity(71).profileUid,
          );
        }
      },
    );
  }

  test(
    're-export rejects a foreign provider and disagreeing fixed tokens',
    () async {
      final trusted = await File(
        p.join('test', 'fixtures', 'worker-client-policy-roundtrip-v1.zip'),
      ).readAsBytes();
      final rows = await db.profilesDao.query().get();
      final bytes = _worker(rows, trusted: trusted);
      final package = const WorkerV1Parser().parse(bytes);
      final source = utf8.decode(package.files['config.yaml']!);
      for (final edited in [
        source.replaceFirst(
          unifiedBackupCustomBaseUrl,
          'https://foreign.example',
        ),
        source.replaceFirst('/fixed-token', '/another-token'),
        source.replaceFirst('/fixed-token', '/fixed-token?bad'),
      ]) {
        expect(edited, isNot(source));
        final data = utf8.encode(edited);
        final manifest = package.manifest.raw;
        final record = (manifest['files'] as Map)['config.yaml'] as Map;
        record['sha256'] = sha256.convert(data).toString();
        record['contentLength'] = data.length;
        final zip = _zip({
          for (final entry in package.files.entries)
            entry.key: utf8.decode(entry.value),
          'config.yaml': edited,
          'manifest.json': jsonEncode(manifest),
        });
        const WorkerV1Parser().parse(zip);
        expect(() => _worker(rows, trusted: zip), throwsStateError);
      }
    },
  );

  for (final target in [72, null]) {
    test('V2 cannot reactivate a detached rule on $target', () async {
      await db.customStatement('DELETE FROM profile_rule_mapping');
      await db.customStatement('DELETE FROM rules');
      await db.customStatement(
        'INSERT INTO profile_rule_mapping (id, profile_id, rule_id, scene) VALUES (?, ?, 11, ?)',
        ['orphan', target, target == null ? null : 'added'],
      );
      await expectLater(
        service.restoreBytes(_v2(), override: false),
        throwsA(isA<RestoreValidationException>()),
      );
      expect(await db.rulesDao.queryAddedRules(72).get(), isEmpty);
      expect(await db.rulesDao.queryAllRules(), isEmpty);
    });
  }

  for (final replace in [true, false]) {
    test(
      'two standalone round trips preserve effective policy, override=$replace',
      () async {
        for (var round = 0; round < 2; round++) {
          final rows = await db.profilesDao.query().get();
          final bytes = _worker(rows);
          final package = const WorkerV1Parser().parse(bytes);
          expect(
            package.files.keys.any((name) => name.endsWith('.js')),
            isFalse,
          );
          expect(
            package.files.values.any(
              (bytes) => utf8
                  .decode(bytes, allowMalformed: true)
                  .contains('private code'),
            ),
            isFalse,
          );
          final result = await service.restoreBytes(bytes, override: replace);
          expect(result.currentProfileId, 71);
          final restored = await db.profilesDao.query().get();
          expect(restored.map((row) => row.id), [71, 72, 73]);
          await expectScript(restored.first);
          for (final row in restored) {
            expect(await profileFile(row.id).readAsString(), _yaml);
            expect(row.autoUpdate, isFalse);
            expect(row.autoUpdateDuration, const Duration(minutes: 37));
          }
          expect(restored[1].overwriteType, OverwriteType.standard);
          final row = restored[1];
          final source = loadYaml(await profileFile(row.id).readAsString());
          final materialized = await makeRealProfileTask(
            MakeRealProfileState(
              profilesPath: paths.profilesDirectory,
              profileId: row.id,
              rawConfig: jsonDecode(jsonEncode(source)) as Map<String, dynamic>,
              realPatchConfig: const PatchClashConfig(),
              overrideDns: false,
              appendSystemDns: false,
              proxyGroups: const [],
              rules: const [],
              addedRules: await db.rulesDao.queryAddedRules(row.id).get(),
              defaultUA: 'test',
            ),
          );
          expect(loadYaml(materialized.a)['rules'], [
            'DOMAIN,private.example,DIRECT',
            'MATCH,REJECT',
          ]);
          expect(restored.last.overwriteType, OverwriteType.custom);
          expect(
            (await db.rulesDao.queryProfileCustomRules(restored.last.id).get())
                .single
                .content,
            'private.example',
          );
          expect(
            (await db.proxyGroupsDao.query(restored.last.id).get()).single.name,
            _group.name,
          );
        }
      },
    );

    test(
      'trusted baseline and archive UID do not redirect a local script, override=$replace',
      () async {
        final trusted = await File(
          p.join('test', 'fixtures', 'worker-client-policy-roundtrip-v1.zip'),
        ).readAsBytes();
        final bytes = _worker([
          _profile.copyWith(id: 0x10000000),
        ], trusted: trusted);
        expect(
          const WorkerV1Parser().parse(bytes).profilesYaml['current'],
          'R10000000',
        );
        final result = await service.restoreBytes(bytes, override: replace);
        expect(result.currentProfileId, 71);
        await expectScript(
          (await db.profilesDao.query().get()).firstWhere((r) => r.id == 71),
        );
        expect(
          await File(paths.workerUnifiedArchivePath!).readAsBytes(),
          bytes,
        );
      },
    );

    test(
      'Verge UID colliding with a different token inherits nothing, override=$replace',
      () async {
        final bytes = _verge('https://source.example/sub?token=case');
        final result = await service.restoreBytes(bytes, override: replace);
        expect(result.currentProfileId, isNot(71));
        final rows = await db.profilesDao.query().get();
        final row = rows.singleWhere((r) => r.id == result.currentProfileId);
        expect(row.scriptId, isNull);
        expect(row.overwriteType, OverwriteType.standard);
        expect(row.selectedMap, isEmpty);
        expect(await db.rulesDao.queryAddedRules(row.id).get(), isEmpty);
        if (!replace) await expectScript(rows.singleWhere((r) => r.id == 71));
        final repeated = await service.restoreBytes(bytes, override: replace);
        expect(repeated.currentProfileId, row.id);
      },
    );

    test('V2 owns the script and rule relations, override=$replace', () async {
      final result = await service.restoreBytes(_v2(), override: replace);
      expect(result.currentProfileId, 71);
      final rows = await db.profilesDao.query().get();
      expect(rows.length, replace ? 1 : 3);
      await expectScript(rows.singleWhere((r) => r.id == 71));
      expect(
        (await db.rulesDao.queryAddedRules(71).get()).single.content,
        _rule.content,
      );
    });
  }

  test(
    'incoming and existing duplicate URLs cannot silently claim a binding',
    () async {
      final duplicate = _profile.copyWith(id: 99);
      await expectLater(
        service.restoreBytes(_worker([_profile, duplicate]), override: true),
        throwsA(isA<RestoreValidationException>()),
      );
      await db.restoreProfilesOnly([duplicate]);
      await expectLater(
        service.restoreBytes(_worker([_profile]), override: false),
        throwsA(isA<RestoreValidationException>()),
      );
      await expectScript(
        (await db.profilesDao.query().get()).firstWhere((r) => r.id == 71),
      );
    },
  );

  test(
    'local content and derived UID are both verified, including after preflight',
    () async {
      final local = _profile.copyWith(url: '', autoUpdate: false);
      await db.restoreProfilesOnly([local]);
      final bytes = _worker([local]);
      await service.restoreBytes(bytes, override: true);
      await expectScript((await db.profilesDao.query().get()).single);
      final raced = UnifiedBackupService(
        database: db,
        paths: paths,
        validateProfileYaml: (id, _) async {
          await profileFile(id).writeAsString('new local data');
        },
      );
      await expectLater(
        raced.restoreBytes(bytes, override: true),
        throwsA(isA<RestoreValidationException>()),
      );
      expect(await profileFile(71).readAsString(), 'new local data');
      final result = await service.restoreBytes(bytes, override: false);
      expect(result.currentProfileId, isNot(71));
      final imported = (await db.profilesDao.query().get()).singleWhere(
        (r) => r.id == result.currentProfileId,
      );
      expect(imported.scriptId, isNull);
      expect(await db.rulesDao.queryAddedRules(imported.id).get(), isEmpty);
    },
  );

  test(
    'V2 conflicts cannot overwrite an unrelated script or profile during merge',
    () async {
      for (final bytes in [
        _v2(script: 'different code'),
        _v2(url: 'https://other.example'),
      ]) {
        await expectLater(
          service.restoreBytes(bytes, override: false),
          throwsA(isA<RestoreValidationException>()),
        );
        await expectScript(
          (await db.profilesDao.query().get()).firstWhere((r) => r.id == 71),
        );
      }
    },
  );

  test(
    'a detached rule cannot bind to an unrecognized Worker profile',
    () async {
      final incoming = _profile.copyWith(
        id: 200,
        url: 'https://unrelated.example/',
      );
      final id = deriveClashVergeProfileId(
        deriveUnifiedIdentity(200).profileUid,
      );
      await db.rulesDao.putProfileAddedRule(id, _rule);
      final result = await service.restoreBytes(
        _worker([incoming]),
        override: true,
      );
      expect(result.currentProfileId, isNot(id));
      expect(
        await db.rulesDao.queryAddedRules(result.currentProfileId!).get(),
        isEmpty,
      );
    },
  );
}
