import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List archive({required bool policies, required bool settings}) {
  final metadata = {
    'backupType': policies ? 'profiles_only_v2' : 'profiles_only_v1',
    'currentProfileId': 7,
    'profiles': [
      {'id': 7, 'label': 'sample', 'url': 'https://example.invalid/new'},
    ],
    if (policies)
      'proxyGroups': [
        {
          'profileId': 7,
          'id': 70,
          'name': 'Sample group',
          'type': 'select',
          'proxies': ['DIRECT'],
        },
      ],
    if (settings)
      'config': {'currentProfileId': 7, 'overrideDns': true, 'themeProps': {}},
  };
  final data = Archive()
    ..addFile(ArchiveFile.string('metadata.json', jsonEncode(metadata)))
    ..addFile(ArchiveFile.string('profiles/7.yaml', 'proxies: []'));
  return Uint8List.fromList(ZipEncoder().encode(data));
}

void main() {
  for (final (policies, settings) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    for (final replace in [false, true]) {
      test(
        'restore preview and commit policies=$policies settings=$settings replace=$replace',
        () async {
          final temp = await Directory.systemTemp.createTemp('scope-test-');
          final db = Database(NativeDatabase.memory());
          addTearDown(() async {
            await db.close();
            await temp.delete(recursive: true);
          });
          await db.restore(
            const [
              Profile(
                id: 2,
                url: 'https://example.invalid/other',
                autoUpdateDuration: Duration(days: 1),
              ),
            ],
            [
              Script(
                id: 10,
                label: 'existing',
                lastUpdateTime: DateTime.utc(2025),
              ),
            ],
            const [],
            const [],
            const [],
          );
          const account = DAVProps(
            uri: 'https://example.invalid/dav',
            user: 'sample',
            password: 'fixture',
          );
          var local = const Config(
            currentProfileId: 2,
            themeProps: ThemeProps(),
            davProps: account,
            overrideDns: false,
          );
          final prepared = await UnifiedBackupService.inspect(
            archive(policies: policies, settings: settings),
          );
          final message = restoreScopeText(
            prepared,
            replace: replace,
            zh: true,
          );
          expect(message, contains(replace ? '覆盖本机订阅列表' : '保留备份之外的订阅'));
          expect(
            message,
            contains(policies ? (replace ? '替换本机脚本' : '合并脚本') : '不导入脚本'),
          );
          expect(message, contains(settings ? '将恢复应用设置' : '保留本机应用设置'));
          expect(message, isNot(contains(account.password)));
          expect((await db.profilesDao.query().get()).single.id, 2);
          final service = UnifiedBackupService(
            database: db,
            paths: RestorePaths(
              profilesDirectory: '${temp.path}/profiles',
              scriptsDirectory: '${temp.path}/scripts',
            ),
            readConfig: () async => local,
            compareAndSetConfig: (before, after) async {
              if (local != before) return null;
              local = after!;
              return true;
            },
          );
          await service.restorePrepared(prepared, override: replace);
          expect(
            (await db.profilesDao.query().get()).map((row) => row.id),
            unorderedEquals([7, if (!replace) 2]),
          );
          expect(
            (await db.scriptsDao.query().get()).isEmpty,
            policies && replace,
          );
          expect((await db.proxyGroupsDao.query(7).get()).isNotEmpty, policies);
          expect(local.currentProfileId, 7);
          expect(local.overrideDns, settings);
          expect(local.davProps, account);
        },
      );
    }
  }
}
