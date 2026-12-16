import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory home;
  late Database db;
  late RestorePaths paths;
  late File source, owner, archive, generation;
  late Directory pending;
  late RestoreBundle bundle;
  late Config? config;
  const initial = Config(
    themeProps: defaultThemeProps,
    currentProfileId: 7,
    davProps: DAVProps(
      uri: 'https://local.invalid/dav',
      user: 'private-user',
      password: 'private-password',
    ),
  );
  const next = Config(themeProps: defaultThemeProps, overrideDns: true);
  const prior = Profile(
    id: 7,
    label: 'old',
    autoUpdateDuration: Duration(hours: 24),
  );

  Database open() => Database(NativeDatabase(File(p.join(home.path, 'db'))));

  Future<void> reopen() async {
    await db.close();
    db = open();
  }

  RestoreService service({
    RestoreProgressCallback? progress,
    Future<void> Function()? prepare,
    bool failSettingsRollback = false,
  }) => RestoreService(
    database: db,
    paths: paths,
    onProgress: progress,
    prepareRestore: prepare,
    readConfig: () async => config,
    compareAndSetConfig: (expected, value) async {
      if (expected != config) return null;
      if (failSettingsRollback && value?.overrideDns != true) return false;
      config = value;
      return true;
    },
  );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('journal-test-');
    pending = Directory(p.join(home.path, '.restore-pending'));
    db = open();
    archive = File(p.join(home.path, 'archive.zip'));
    paths = RestorePaths(
      profilesDirectory: p.join(home.path, 'profiles'),
      scriptsDirectory: p.join(home.path, 'scripts'),
      workerUnifiedArchivePath: archive.path,
    );
    await db.restore([prior], [], [], [], []);
    source = File(p.join(paths.profilesDirectory, '7.yaml'));
    owner = profileOwnerFile(home.path, 7);
    generation = File(p.join(home.path, '.provider-generations', '7'));
    for (final file in [source, owner, generation, archive]) {
      await file.parent.create(recursive: true);
      await file.writeAsString('old');
    }
    config = initial;
    bundle = RestoreBundle(
      sourceFormat: BackupSourceFormat.slclashProfilesV2,
      profiles: [prior.copyWith(label: 'new')],
      config: next,
      providerCachePolicy: ProviderCachePolicy.invalidateRestoredProfiles,
      replaceWorkerUnifiedArchive: true,
      workerUnifiedArchive: Uint8List.fromList('new'.codeUnits),
      files: [
        StagedRestoreFile(
          relativePath: 'profiles/7.yaml',
          bytes: Uint8List.fromList('new'.codeUnits),
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
    await home.delete(recursive: true);
  });

  Future<void> expectOld() async {
    for (final file in [source, owner, generation, archive]) {
      expect(await file.readAsString(), 'old');
    }
    expect((await db.profilesDao.query().get()).single.label, 'old');
    expect(await pending.exists(), isFalse);
  }

  Future<void> interruptRollback() async {
    await expectLater(
      service(
        progress: (stage, _) {
          if (stage == 'settings-applied' || stage == 'rollback-moved') {
            throw StateError('interrupted');
          }
        },
        failSettingsRollback: true,
      ).restore(bundle),
      throwsA(isA<RestoreRollbackException>()),
    );
    expect(await pending.exists(), isTrue);
    final plan = await File(p.join(pending.path, 'plan')).readAsString();
    expect(plan, isNot(contains('private-password')));
    expect(plan, isNot(contains('private-user')));
    expect(config?.overrideDns, isTrue);
    await reopen();
  }

  for (final existed in [false, true]) {
    test(
      'rollback restores legacy generation root existence $existed',
      () async {
        await generation.delete();
        if (!existed) await generation.parent.delete();
        await interruptRollback();
        await service().recoverPending();
        await reopen();
        await service().recoverPending();
        expect(await generation.parent.exists(), existed);
        expect(await generation.exists(), isFalse);
        expect(await source.readAsString(), 'old');
      },
    );
  }

  test('rollback leaves unrelated generation files intact', () async {
    await generation.delete();
    await generation.parent.delete();
    await interruptRollback();
    final other = File(p.join(generation.parent.path, '8'));
    await other.writeAsString('unrelated');
    await service().recoverPending();
    expect(await other.readAsString(), 'unrelated');
    expect(await generation.exists(), isFalse);
  });

  test(
    'cold startup resumes a partial rollback twice without a second swap',
    () async {
      await interruptRollback();
      await expectLater(
        service(
          progress: (stage, _) {
            if (stage == 'old-restored') throw StateError('interrupted again');
          },
        ).recoverPending(),
        throwsStateError,
      );
      await reopen();
      await service().recoverPending();
      await expectOld();
      expect(config, initial);
      await reopen();
      await service().recoverPending();
      await expectOld();
      expect(config, initial);
    },
  );

  test(
    'first install rollback removes only the attempted preference',
    () async {
      config = null;
      await interruptRollback();
      await service().recoverPending();
      await expectOld();
      expect(config, isNull);
    },
  );

  test('newer preferences survive incomplete rollback and restart', () async {
    await interruptRollback();
    final edit = initial.copyWith(currentProfileId: 42);
    config = edit;
    await service().recoverPending();
    await expectOld();
    expect(config, edit);
  });

  test(
    'committed receipt finishes cleanup without restoring stale files',
    () async {
      await expectLater(
        service(
          progress: (stage, _) {
            if (stage == 'sqlite-committed') throw StateError('lost reply');
          },
        ).restore(bundle),
        throwsStateError,
      );
      expect(await pending.exists(), isTrue);
      for (var i = 0; i < 2; i++) {
        await reopen();
        await service().recoverPending();
        expect(await pending.exists(), isFalse);
        expect((await db.profilesDao.query().get()).single.label, 'new');
        expect(await source.readAsString(), 'new');
        expect(await archive.readAsString(), 'new');
        expect(
          await generation.readAsString(),
          matches(RegExp(r'^[a-f0-9]{32}$')),
        );
        expect(await owner.readAsString(), matches(RegExp(r'^[a-f0-9]{32}$')));
        expect(config?.overrideDns, isTrue);
      }
    },
  );

  test(
    'tampered plan cannot move even one file or erase the undo slot',
    () async {
      await interruptRollback();
      final plan = File(p.join(pending.path, 'plan'));
      final valid = await plan.readAsString();
      await plan.writeAsString(valid.replaceAll('profile:7', '../elsewhere'));
      final before = pending.listSync().map((f) => f.path).toSet();
      await expectLater(
        service().recoverPending(),
        throwsA(isA<RestoreValidationException>()),
      );
      expect(pending.listSync().map((f) => f.path).toSet(), before);
      await plan.writeAsString(valid);
      await service().recoverPending();
      await expectOld();
    },
  );

  test(
    'a new file appearing in the middle of rollback is never overwritten',
    () async {
      await interruptRollback();
      await archive.writeAsString('subsequent edit');
      await expectLater(
        service().recoverPending(),
        throwsA(isA<RestoreValidationException>()),
      );
      expect(await pending.exists(), isTrue);
      expect(await archive.readAsString(), 'subsequent edit');
    },
  );

  test(
    'native refusal happens behind the barrier and before the first move',
    () async {
      var attempted = false;
      await expectLater(
        service(
          prepare: () async {
            attempted = true;
            expect(await pending.exists(), isTrue);
            expect(await source.readAsString(), 'old');
            throw StateError('core busy');
          },
        ).restore(bundle),
        throwsStateError,
      );
      expect(attempted, isTrue);
      await expectOld();
    },
  );

  test('partial staging has no authority over live files', () async {
    await pending.create();
    await File(p.join(pending.path, 'new-0')).writeAsString('truncated');
    await File(p.join(pending.path, 'plan.tmp')).writeAsString('{');
    await service().recoverPending();
    await service().recoverPending();
    await expectOld();
    expect(config, initial);
  });

  test(
    'subscription-only commit records selection before activation',
    () async {
      final selected = RestoreBundle(
        sourceFormat: BackupSourceFormat.workerUnifiedV1,
        scope: RestoreScope.profilesOnly,
        profiles: [prior.copyWith(id: 9)],
        files: [
          StagedRestoreFile(
            relativePath: 'profiles/9.yaml',
            bytes: Uint8List.fromList('fresh'.codeUnits),
          ),
        ],
      );
      await expectLater(
        service(
          progress: (stage, _) {
            if (stage == 'sqlite-committed') throw StateError('lost response');
          },
        ).restore(selected),
        throwsStateError,
      );
      await reopen();
      await service().recoverPending();
      expect(config, initial.copyWith(currentProfileId: 9));
      final result = await service().restore(selected);
      expect(result.currentProfileId, 9);
      expect(result.config, isNull);
      expect(config, initial.copyWith(currentProfileId: 9));
    },
  );

  for (final firstInstall in [false, true]) {
    test(
      'failed rollback cache is not disk proof (first install $firstInstall)',
      () async {
        final previous = firstInstall ? null : initial;
        config = previous;
        Config? disk = previous;
        var writes = 0;
        final restore = RestoreService(
          database: db,
          paths: paths,
          readConfig: () async => config,
          compareAndSetConfig: (expected, value) async {
            if (config != expected) return null;
            config = value;
            if (++writes == 2) return false;
            disk = value;
            return true;
          },
          onProgress: (stage, _) {
            if (stage == 'settings-applied') throw StateError('failed commit');
          },
        );
        await expectLater(
          restore.restore(bundle),
          throwsA(isA<RestoreRollbackException>()),
        );
        expect(config, previous);
        expect(disk?.overrideDns, isTrue);
        await restore.recoverPending();
        await restore.recoverPending();
        expect(writes, 3);
        expect(disk, previous);
        await expectOld();
      },
    );
  }

  test(
    'settings-only compensation never replays completed file undo',
    () async {
      await expectLater(
        service(
          progress: (stage, _) {
            if (stage == 'settings-applied') throw StateError('failed commit');
          },
          failSettingsRollback: true,
        ).restore(bundle),
        throwsA(isA<RestoreRollbackException>()),
      );
      expect(await pending.exists(), isTrue);
      // A deletion committed under a newer source gate.
      await db.deleteProfileLifetime(7);
      await source.delete();
      await owner.delete();
      await reopen();
      await service().recoverPending();
      expect(await pending.exists(), isFalse);
      expect(await source.exists(), isFalse);
      expect(await owner.exists(), isFalse);
      expect(await db.profilesDao.query().get(), isEmpty);
    },
  );
}
