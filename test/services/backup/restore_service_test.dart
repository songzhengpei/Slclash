import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Database db;
  late RestorePaths paths;

  Profile profile(int id, {int? scriptId}) => Profile(
    id: id,
    label: 'profile-$id',
    autoUpdateDuration: const Duration(hours: 24),
    scriptId: scriptId,
  );

  RestoreBundle incoming(int id, {bool settings = false}) => RestoreBundle(
    sourceFormat: BackupSourceFormat.slclashProfilesV2,
    profiles: [profile(id)],
    config: settings ? const Config(themeProps: defaultThemeProps) : null,
    files: [
      StagedRestoreFile(
        relativePath: 'profiles/$id.yaml',
        bytes: Uint8List.fromList('incoming'.codeUnits),
      ),
    ],
  );

  File source(int id) => File(p.join(paths.profilesDirectory, '$id.yaml'));

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('restore-service-test-');
    db = Database(NativeDatabase.memory());
    paths = RestorePaths(
      profilesDirectory: p.join(temp.path, 'profiles'),
      scriptsDirectory: p.join(temp.path, 'scripts'),
    );
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  test('rejects missing profile yaml before changing the database', () async {
    final service = RestoreService(database: db, paths: paths);

    await expectLater(
      service.restore(
        RestoreBundle(
          sourceFormat: BackupSourceFormat.workerUnifiedV1,
          profiles: [profile(1)],
        ),
      ),
      throwsA(isA<RestoreValidationException>()),
    );
    expect(await db.profilesDao.query().get(), isEmpty);
  });

  test('rejects script metadata without a non-empty JavaScript file', () async {
    final script = Script(
      id: 9,
      label: 'missing',
      lastUpdateTime: DateTime.utc(2026),
    );
    await expectLater(
      RestoreService(database: db, paths: paths).restore(
        RestoreBundle(
          sourceFormat: BackupSourceFormat.slclashProfilesV2,
          profiles: [profile(1, scriptId: 9)],
          scripts: [script],
          files: [
            StagedRestoreFile(
              relativePath: 'profiles/1.yaml',
              bytes: Uint8List.fromList('proxies: []'.codeUnits),
            ),
          ],
        ),
      ),
      throwsA(isA<RestoreValidationException>()),
    );
    expect(await db.profilesDao.query().get(), isEmpty);
  });

  test('commits profile and invalidates its provider cache', () async {
    final priorOwner = await captureProfileOwner(temp.path, 1);
    final provider = File(p.join(paths.providersDirectory, '1', 'cache.yaml'));
    await provider.parent.create(recursive: true);
    await provider.writeAsString('stale');
    final stages = <String>[];
    final service = RestoreService(
      database: db,
      paths: paths,
      onProgress: (stage, profileCount) {
        stages.add('$stage:$profileCount');
      },
    );

    final result = await service.restore(
      RestoreBundle(
        sourceFormat: BackupSourceFormat.workerUnifiedV1,
        profiles: [profile(1)],
        currentProfileId: 1,
        providerCachePolicy: ProviderCachePolicy.invalidateRestoredProfiles,
        files: [
          StagedRestoreFile(
            relativePath: 'profiles/1.yaml',
            bytes: Uint8List.fromList('proxies: []'.codeUnits),
          ),
        ],
      ),
    );

    expect(result.currentProfileId, 1);
    expect((await db.profilesDao.query().get()).single.id, 1);
    expect(
      await File(p.join(paths.profilesDirectory, '1.yaml')).readAsString(),
      'proxies: []',
    );
    // An already-running provider may still use this path. The next setup
    // must instead address a new, previously empty cache generation.
    expect(await provider.readAsString(), 'stale');
    expect(
      await File(p.join(temp.path, '.provider-generations', '1')).readAsString(),
      matches(RegExp(r'^[0-9a-f]{32}$')),
    );
    expect(
      await profileOwnerFile(temp.path, 1).readAsString(),
      isNot(priorOwner),
    );
    expect(stages, [
      'validated:1',
      'journal-ready:1',
      'database-restored:1',
      'old-moved:0',
      'new-installed:0',
      'new-installed:1',
      'new-installed:2',
      'files-committed:1',
      'archive-committed:1',
      'sqlite-committed:1',
      'committed:1',
    ]);
  });

  test('override invalidates snapshots and orphan provider caches', () async {
    final old = profile(9);
    await db.restore([old], [], [], [], [], isOverride: true);
    await db.customStatement(
      'INSERT INTO proxy_groups_snapshots '
      '(profile_id, groups, snapshot_version, updated_at) VALUES (?, ?, ?, ?)',
      [9, '[]', 1, DateTime.now().millisecondsSinceEpoch],
    );
    final orphan = File(p.join(paths.providersDirectory, '9', 'stale.yaml'));
    await orphan.parent.create(recursive: true);
    await orphan.writeAsString('stale');

    await RestoreService(database: db, paths: paths).restore(
      RestoreBundle(
        sourceFormat: BackupSourceFormat.workerUnifiedV1,
        profiles: [profile(1)],
        files: [
          StagedRestoreFile(
            relativePath: 'profiles/1.yaml',
            bytes: Uint8List.fromList('proxies: []'.codeUnits),
          ),
        ],
        providerCachePolicy: ProviderCachePolicy.invalidateRestoredProfiles,
      ),
    );

    expect(await db.proxyGroupsSnapshotsDao.getSnapshot(9), isNull);
    expect(await orphan.readAsString(), 'stale');
    expect(
      await File(p.join(temp.path, '.provider-generations', '9')).readAsString(),
      matches(RegExp(r'^[0-9a-f]{32}$')),
    );
  });

  test('filesystem failure rolls back database and replaced files', () async {
    final old = profile(1);
    await db.restore([old], [], [], [], [], isOverride: true);
    final oldFile = File(p.join(paths.profilesDirectory, '1.yaml'));
    await oldFile.parent.create(recursive: true);
    await oldFile.writeAsString('old');
    // A blocker in the scripts path must be rejected before the swap.
    await File(paths.scriptsDirectory).writeAsString('blocker');
    final script = Script(
      id: 9,
      label: 'script',
      lastUpdateTime: DateTime.utc(2026),
    );
    final service = RestoreService(database: db, paths: paths);

    await expectLater(
      service.restore(
        RestoreBundle(
          sourceFormat: BackupSourceFormat.slclashProfilesV2,
          profiles: [profile(2, scriptId: 9)],
          scripts: [script],
          files: [
            StagedRestoreFile(
              relativePath: 'profiles/2.yaml',
              bytes: Uint8List.fromList('proxies: []'.codeUnits),
            ),
            StagedRestoreFile(
              relativePath: 'scripts/9.js',
              bytes: Uint8List.fromList('return {};'.codeUnits),
            ),
          ],
        ),
      ),
      throwsA(anything),
    );

    expect((await db.profilesDao.query().get()).single.id, 1);
    expect(await oldFile.readAsString(), 'old');
    expect(
      await File(p.join(paths.profilesDirectory, '2.yaml')).exists(),
      false,
    );
  });

  test('settings persistence failure rolls back database and files', () async {
    final old = profile(1);
    await db.restore([old], [], [], [], [], isOverride: true);
    final oldFile = File(p.join(paths.profilesDirectory, '1.yaml'));
    await oldFile.parent.create(recursive: true);
    await oldFile.writeAsString('old');
    var storedConfig = const Config(
      themeProps: defaultThemeProps,
      overrideDns: false,
    );
    var firstWrite = true;
    final service = RestoreService(
      database: db,
      paths: paths,
      readConfig: () async => storedConfig,
      writeConfig: (config) async {
        storedConfig = config;
        if (firstWrite) {
          firstWrite = false;
          return false;
        }
        return true;
      },
    );

    await expectLater(
      service.restore(
        RestoreBundle(
          sourceFormat: BackupSourceFormat.slclashProfilesV2,
          profiles: [profile(2)],
          config: const Config(
            themeProps: defaultThemeProps,
            overrideDns: true,
          ),
          files: [
            StagedRestoreFile(
              relativePath: 'profiles/2.yaml',
              bytes: Uint8List.fromList('proxies: []'.codeUnits),
            ),
          ],
        ),
      ),
      throwsA(isA<RestoreValidationException>()),
    );

    expect((await db.profilesDao.query().get()).single.id, 1);
    expect(await oldFile.readAsString(), 'old');
    expect(storedConfig.overrideDns, false);
  });

  test(
    'restore failure preserves the previous Worker archive snapshot',
    () async {
      final archivePath = p.join(temp.path, 'unified', 'worker-v1.zip');
      final oldArchive = File(archivePath);
      await oldArchive.parent.create(recursive: true);
      await oldArchive.writeAsString('old-archive');
      final service = RestoreService(
        database: db,
        paths: RestorePaths(
          profilesDirectory: paths.profilesDirectory,
          scriptsDirectory: paths.scriptsDirectory,
          workerUnifiedArchivePath: archivePath,
        ),
        readConfig: () async => const Config(themeProps: defaultThemeProps),
        writeConfig: (_) async => false,
      );

      await expectLater(
        service.restore(
          RestoreBundle(
            sourceFormat: BackupSourceFormat.workerUnifiedV1,
            profiles: [profile(1)],
            config: const Config(themeProps: defaultThemeProps),
            workerUnifiedArchive: Uint8List.fromList('new-archive'.codeUnits),
            replaceWorkerUnifiedArchive: true,
            files: [
              StagedRestoreFile(
                relativePath: 'profiles/1.yaml',
                bytes: Uint8List.fromList('proxies: []'.codeUnits),
              ),
            ],
          ),
        ),
        throwsA(isA<RestoreValidationException>()),
      );

      expect(await oldArchive.readAsString(), 'old-archive');
      expect(await db.profilesDao.query().get(), isEmpty);
    },
  );

  test('restore without a Worker snapshot clears the stale snapshot', () async {
    final archivePath = p.join(temp.path, 'unified', 'worker-v1.zip');
    final oldArchive = File(archivePath);
    await oldArchive.parent.create(recursive: true);
    await oldArchive.writeAsString('stale-archive');

    await RestoreService(
      database: db,
      paths: RestorePaths(
        profilesDirectory: paths.profilesDirectory,
        scriptsDirectory: paths.scriptsDirectory,
        workerUnifiedArchivePath: archivePath,
      ),
    ).restore(
      RestoreBundle(
        sourceFormat: BackupSourceFormat.slclashProfilesV2,
        profiles: [profile(1)],
        replaceWorkerUnifiedArchive: true,
        files: [
          StagedRestoreFile(
            relativePath: 'profiles/1.yaml',
            bytes: Uint8List.fromList('proxies: []'.codeUnits),
          ),
        ],
      ),
    );

    expect(await oldArchive.exists(), false);
  });

  test('restored settings retain current device WebDAV credentials', () async {
    const localDav = DAVProps(
      uri: 'https://local.example/dav',
      user: 'local-user',
      password: 'local-secret',
    );
    Config? storedConfig = const Config(
      themeProps: defaultThemeProps,
      davProps: localDav,
    );
    final result =
        await RestoreService(
          database: db,
          paths: paths,
          readConfig: () async => storedConfig,
          writeConfig: (config) async {
            storedConfig = config;
            return true;
          },
        ).restore(
          RestoreBundle(
            sourceFormat: BackupSourceFormat.slclashProfilesV2,
            profiles: [profile(1)],
            config: const Config(
              themeProps: defaultThemeProps,
              overrideDns: true,
              davProps: DAVProps(
                uri: 'https://backup.example/dav',
                user: 'backup-user',
                password: 'backup-secret',
              ),
            ),
            files: [
              StagedRestoreFile(
                relativePath: 'profiles/1.yaml',
                bytes: Uint8List.fromList('proxies: []'.codeUnits),
              ),
            ],
          ),
        );

    expect(result.config?.davProps, localDav);
    expect(storedConfig?.davProps, localDav);
    expect(storedConfig?.overrideDns, true);
  });
  test('failed restore snapshots an active refresh after it drains', () async {
    final owner = ProfileSourceMutationOwner();
    await db.restore([profile(1)], [], [], [], []);
    await source(1).parent.create(recursive: true);
    await source(1).writeAsString('A');
    final entered = Completer<void>();
    final release = Completer<void>();
    final refresh = owner.commit(owner.begin(1), () async {
      entered.complete();
      await release.future;
      await db.restore([profile(1).copyWith(label: 'B')], [], [], [], []);
      await source(1).writeAsString('B');
    });
    await entered.future;
    final validated = Completer<void>();
    final restore = RestoreService(
      database: db,
      paths: paths,
      sourceMutationOwner: owner,
      onProgress: (stage, _) {
        if (stage == 'validated') validated.complete();
        if (stage == 'files-committed') throw StateError('rollback');
      },
    ).restore(incoming(1));
    await validated.future;
    release.complete();
    await refresh;
    await expectLater(restore, throwsStateError);
    expect((await db.profilesDao.query().get()).single.label, 'B');
    expect(await source(1).readAsString(), 'B');
  });

  test('overwrite cannot remove an id added during validation', () async {
    await db.restore([profile(1)], [], [], [], []);
    final service = RestoreService(
      database: db,
      paths: paths,
      validateProfileYaml: (_, _) async {
        await db.restore([profile(3)], [], [], [], []);
        await source(3).parent.create(recursive: true);
        await source(3).writeAsString('new');
      },
    );
    await expectLater(
      service.restore(incoming(2)),
      throwsA(isA<RestoreValidationException>()),
    );
    expect((await db.profilesDao.query().get()).map((p) => p.id), [1, 3]);
    expect(await source(3).readAsString(), 'new');
    expect(await source(2).exists(), isFalse);
  });

  test(
    'deferred SQLite COMMIT failure compensates before queued writes',
    () async {
      await db.restore([profile(1)], [], [], [], []);
      await source(1).parent.create(recursive: true);
      await source(1).writeAsString('old');
      final priorOwner = await captureProfileOwner(temp.path, 1);
      // The trigger succeeds inside the transaction. The missing parent is
      // checked only at COMMIT, after files and preferences have been replaced.
      await db.customStatement('PRAGMA foreign_keys = ON');
      await db.customStatement(
        'CREATE TABLE restore_fk (ref INTEGER REFERENCES profiles(id) '
        'DEFERRABLE INITIALLY DEFERRED)',
      );
      await db.customStatement(
        'CREATE TRIGGER fail_commit AFTER INSERT ON profiles WHEN NEW.id = 2 '
        'BEGIN INSERT INTO restore_fk VALUES (999); END',
      );
      final owner = ProfileSourceMutationOwner();
      const old = Config(themeProps: defaultThemeProps, currentProfileId: 1);
      final writes = <int?>[];
      final order = <String>[];
      late Future<ProfileSourceMutationOutcome> queued;
      final service = RestoreService(
        database: db,
        paths: paths,
        sourceMutationOwner: owner,
        readConfig: () async => old,
        writeConfig: (config) async {
          writes.add(config.currentProfileId);
          if (writes.length == 1) {
            order.add('applied');
            queued = owner.commit(owner.begin(1), () async {
              order.add('queued');
              expect(await source(1).readAsString(), 'old');
              expect(
                await profileOwnerFile(temp.path, 1).readAsString(),
                priorOwner,
              );
              await source(1).writeAsString('newer');
            });
          } else {
            await Future<void>.delayed(Duration.zero);
            order.add('compensated');
          }
          return true;
        },
      );
      await expectLater(
        service.restore(incoming(2, settings: true)),
        throwsA(predicate<Object>((e) => e.toString().contains('FOREIGN KEY'))),
      );
      expect(await queued, ProfileSourceMutationOutcome.committed);
      expect(writes, [2, 1]);
      expect(order, ['applied', 'compensated', 'queued']);
      expect((await db.profilesDao.query().get()).single.id, 1);
      expect(await source(1).readAsString(), 'newer');
      expect(await source(2).exists(), isFalse);
    },
  );

  test(
    'first-install write that throws after mutation clears only its key',
    () async {
      Config? stored;
      var clears = 0;
      var fail = true;
      final service = RestoreService(
        database: db,
        paths: paths,
        readConfig: () async => stored,
        compareAndSetConfig: (expected, value) async {
          if (stored != expected) return null;
          stored = value;
          if (value == null) {
            clears++;
          } else if (fail) {
            throw StateError('disk');
          }
          return true;
        },
      );
      await expectLater(
        service.restore(incoming(2, settings: true)),
        throwsStateError,
      );
      expect(stored, isNull);
      expect(await source(2).exists(), isFalse);
      fail = false;
      await service.restore(incoming(2, settings: true));
      expect(stored?.currentProfileId, 2);
      expect(clears, 1);
    },
  );

  test('an intervening preference edit survives rollback', () async {
    const newer = Config(themeProps: defaultThemeProps, currentProfileId: 7);
    Config? stored = const Config(themeProps: defaultThemeProps);
    final service = RestoreService(
      database: db,
      paths: paths,
      readConfig: () async => stored,
      compareAndSetConfig: (expected, value) async {
        if (stored != expected) return null;
        stored = newer;
        return false;
      },
    );
    await expectLater(
      service.restore(incoming(1, settings: true)),
      throwsA(isA<RestoreValidationException>()),
    );
    expect(stored, newer);
    expect(await db.profilesDao.query().get(), isEmpty);
  });

  test(
    'a failed compensation is reported and never retried outside the gate',
    () async {
      var attempts = 0;
      final service = RestoreService(
        database: db,
        paths: paths,
        readConfig: () async => const Config(themeProps: defaultThemeProps),
        writeConfig: (_) async {
          attempts++;
          return false;
        },
      );
      await expectLater(
        service.restore(incoming(1, settings: true)),
        throwsA(
          isA<RestoreRollbackException>().having(
            (e) => e.incomplete,
            'incomplete',
            ['settings'],
          ),
        ),
      );
      expect(attempts, 2);
      expect(await source(1).exists(), isFalse);
      expect(await db.profilesDao.query().get(), isEmpty);
    },
  );
}
