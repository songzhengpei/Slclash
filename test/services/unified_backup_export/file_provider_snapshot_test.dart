import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/agent/mcp_settings.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/services/backup/worker_v1_parser.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/unified_backup_export/source_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yaml/yaml.dart';

const _profile = Profile(
  id: 7,
  label: 'local',
  autoUpdateDuration: Duration(hours: 1),
);
const _yaml = '''
proxy-providers:
  r1:
    type: file
    path: r1.yaml
    filter: QA
proxy-groups:
  - name: group
    type: select
    use: [r1]
rules: ["MATCH,DIRECT"]
''';
const _nodes =
    'proxies: [{name: QA-A1, type: socks5, server: 192.0.2.2, port: 1080}]\n';

void main() {
  late Directory root;
  late Directory profiles;
  late Database db;
  late File source;
  late File nodes;
  late String owner;
  late ExternalProvider provider;
  late int calls;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('backup-local-provider-');
    db = Database(NativeDatabase.memory());
    await db.into(db.profiles).insert(_profile.toCompanion());
    profiles = await Directory(p.join(root.path, 'profiles')).create();
    source = await File(p.join(profiles.path, '7.yaml')).writeAsString(_yaml);
    nodes = await File(p.join(root.path, 'r1.yaml')).writeAsString(_nodes);
    owner = await captureProfileOwner(root.path, 7);
    provider = ExternalProvider(
      name: 'r1',
      type: 'Proxy',
      vehicleType: 'File',
      path: nodes.path,
      count: 1,
      generation: 'gen-1',
      updateAt: DateTime.utc(2026),
    );
    calls = 0;
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  Future<Uint8List> backup({
    bool active = true,
    Future<void> Function()? beforeVerify,
  }) => buildCommittedBackup(
    db: db,
    profilesDirectory: profiles.path,
    workerArchivePath: p.join(root.path, 'worker.zip'),
    readCurrentId: () => 7,
    captureFileProviders: () => (
      profileId: 7,
      owner: owner,
      current: () => active,
      providers: () async {
        if (++calls == 2) await beforeVerify?.call();
        return [provider];
      },
    ),
  );

  test(
    'loaded file provider survives restore on a clean installation',
    () async {
      await File(p.join(profiles.path, 'r1.yaml')).writeAsString('wrong root');
      final bytes = await backup();
      expect(await source.readAsString(), _yaml);
      expect(await nodes.readAsString(), _nodes);
      final package = const WorkerV1Parser().parse(bytes);
      final slug = package.manifest.airports.single['slug'];
      expect(
        utf8.decode(package.files['providers/$slug/provider.yaml']!),
        contains('QA-A1'),
      );
      await nodes.delete();

      final target = await Directory.systemTemp.createTemp(
        'backup-new-device-',
      );
      final fresh = Database(NativeDatabase.memory());
      addTearDown(() async {
        await fresh.close();
        await target.delete(recursive: true);
      });
      final paths = RestorePaths(
        profilesDirectory: p.join(target.path, 'profiles'),
        scriptsDirectory: p.join(target.path, 'scripts'),
        workerUnifiedArchivePath: p.join(target.path, 'worker.zip'),
      );
      await UnifiedBackupService(
        database: fresh,
        paths: paths,
      ).restoreBytes(bytes, override: true);
      final profile = (await fresh.profilesDao.query().get()).single;
      final restored = File(p.join(paths.profilesDirectory, profile.fileName));
      final config = loadYaml(await restored.readAsString());
      final r1 = config['proxy-providers']['r1'];
      expect(r1['type'], 'inline');
      expect(r1['path'], isNull);
      expect(r1['filter'], 'QA');
      expect(r1['payload'].single['name'], 'QA-A1');
      expect(config['proxy-groups'].single['use'].single, 'r1');
      expect(await File(p.join(target.path, 'r1.yaml')).exists(), isFalse);
      expect(profile.url, isEmpty);
    },
  );

  test('device MCP preferences stay outside the unified archive', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = McpSettingsStore();
    const token = 'fixture-only-local-mcp-marker';
    await settings.save(const McpSettings(bearerToken: token));
    expect((await settings.load()).bearerToken, token);

    final archive = const WorkerV1Parser().parse(await backup());
    expect(archive.files, contains('manifest.json'));
    expect(archive.files, contains('config.yaml'));
    for (final entry in archive.files.entries) {
      final contents = utf8.decode(entry.value, allowMalformed: true);
      for (final marker in [token, 'slclash_mcp_settings_v1']) {
        expect(entry.key, isNot(contains(marker)));
        expect(contents, isNot(contains(marker)), reason: entry.key);
      }
    }
    expect((await settings.load()).bearerToken, token);
  });

  test('reject unsafe paths before runtime lookup', () async {
    for (final path in [
      '../r1.yaml',
      'nested/r1.yaml',
      'config.yaml',
      '.secret.yaml',
      nodes.path,
    ]) {
      await source.writeAsString(_yaml.replaceFirst('r1.yaml', "'$path'"));
      await expectLater(backup(), throwsFormatException);
    }
    expect(calls, 0);
  });

  test('reject unbound and ambiguous providers', () async {
    await expectLater(backup(active: false), throwsStateError);
    final initial = provider;
    for (final other in [
      initial.copyWith(path: source.path),
      initial.copyWith(type: 'Rule'),
      initial.copyWith(vehicleType: 'HTTP'),
      initial.copyWith(generation: null),
    ]) {
      provider = other;
      await expectLater(backup(), throwsStateError);
    }
    provider = initial;
    await db.into(db.profiles).insert(_profile.copyWith(id: 8).toCompanion());
    await File(p.join(profiles.path, '8.yaml')).writeAsString(_yaml);
    await expectLater(backup(), throwsStateError);
  });

  test('a remote profile cannot claim the file even when selected', () async {
    await db
        .update(db.profiles)
        .replace(
          _profile.copyWith(url: 'https://example.invalid').toCompanion(),
        );
    await expectLater(backup(), throwsFormatException);
    expect(calls, 0);
  });

  test(
    'stale owner, replacement or changed bytes invalidate the snapshot',
    () async {
      await expectLater(
        backup(
          beforeVerify: () async {
            provider = provider.copyWith(generation: 'gen-2');
          },
        ),
        throwsStateError,
      );
      calls = 0;
      await expectLater(
        backup(
          beforeVerify: () async {
            await nodes.writeAsString(_nodes.replaceFirst('QA-A1', 'QA-A2'));
          },
        ),
        throwsStateError,
      );
      calls = 0;
      await expectLater(
        backup(
          beforeVerify: () async {
            await profileOwnerFile(root.path, 7).writeAsString('a' * 32);
          },
        ),
        throwsStateError,
      );
    },
  );

  test('reject links instead of reading their target', () async {
    await nodes.delete();
    // Dart's Windows Link implementation creates directory junctions.
    await Link(
      nodes.path,
    ).create(Platform.isWindows ? profiles.path : source.path);
    await expectLater(backup(), throwsStateError);
  });
}
