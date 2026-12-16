import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/backup/restore_service.dart';
import 'package:fl_clash/services/backup/worker_v1_parser.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/unified_backup_export/identity.dart';
import 'package:fl_clash/services/unified_backup_export/source_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _initial = Profile(
  id: 1,
  label: 'A',
  url: 'https://a.invalid',
  autoUpdateDuration: Duration(hours: 1),
  subscriptionInfo: SubscriptionInfo(total: 10),
);
const _old = 'proxies: [{name: old, type: direct}]\n';
const _new = 'proxies: [{name: new, type: direct}]\n';
const _url = 'https://a.invalid/provider';
const _external = 'proxy-providers: {test: {type: http, url: $_url}}\n';

void main() {
  late Directory home;
  late Directory profiles;
  late File archive;
  late Database db;
  late ProfileSourceMutationOwner gate;
  late int selected;

  File source(int id) => File(p.join(profiles.path, '$id.yaml'));

  setUp(() async {
    gate = ProfileSourceMutationOwner();
    home = await Directory.systemTemp.createTemp('export-source-');
    profiles = await Directory(p.join(home.path, 'profiles')).create();
    archive = File(p.join(home.path, 'worker.zip'));
    db = Database(NativeDatabase.memory());
    await db.customStatement('PRAGMA foreign_keys = ON');
    await db.into(db.profiles).insert(_initial.toCompanion());
    await source(1).writeAsString(_old);
    selected = 1;
  });

  tearDown(() async {
    await db.close();
    await home.delete(recursive: true);
  });

  Future<Uint8List> backup({Future<void> Function()? whileNormalizing}) =>
      buildCommittedBackup(
        db: db,
        profilesDirectory: profiles.path,
        workerArchivePath: archive.path,
        readCurrentId: () => selected,
        owner: gate,
        normalizeProviderContent: (_) async {
          await whileNormalizing?.call();
          return [
            {'name': 'normalized', 'type': 'direct'},
          ];
        },
      );

  Future<void> publish({
    required Profile input,
    Profile? original = _initial,
    bool edit = true,
    void Function()? queued,
    void Function(String)? onProgress,
  }) async {
    final bytes = utf8.encode(_new);
    final target = source(input.id);
    final staged = await stageProfileFile(
      targetPath: target.path,
      bytes: bytes,
      validate: (_) async => '',
    );
    try {
      final write = gate.commit(gate.begin(input.id), () async {
        await commitProfileSource(
          db: db,
          target: target,
          staged: staged,
          bytes: bytes,
          input: input,
          original: original,
          edit: edit,
          response: ProfileSourceResponse(
            bytes: bytes,
            subscriptionInfo: const SubscriptionInfo(total: 20),
            fallbackLabel: null,
          ),
          onProgress: onProgress,
        );
      });
      queued?.call();
      await write;
    } finally {
      await staged.dispose();
    }
  }

  Future<void> restore({bool fail = false, void Function()? onSwap}) async {
    await RestoreService(
      database: db,
      sourceMutationOwner: gate,
      paths: RestorePaths(
        profilesDirectory: profiles.path,
        scriptsDirectory: p.join(home.path, 'scripts'),
        workerUnifiedArchivePath: archive.path,
      ),
      onProgress: (stage, _) {
        if (stage == 'archive-committed') {
          onSwap?.call();
          if (fail) throw StateError('rollback');
        }
      },
    ).restore(
      RestoreBundle(
        scope: RestoreScope.profilesOnly,
        sourceFormat: BackupSourceFormat.workerUnifiedV1,
        profiles: const [_initial],
        currentProfileId: 1,
        replaceWorkerUnifiedArchive: true,
        workerUnifiedArchive: fail ? utf8.encode('uncommitted') : null,
        files: [
          StagedRestoreFile(
            relativePath: 'profiles/1.yaml',
            bytes: utf8.encode(_new),
          ),
        ],
      ),
    );
  }

  void verify(
    Uint8List bytes, {
    required String yaml,
    required String url,
    required int total,
  }) {
    final package = const WorkerV1Parser().parse(bytes);
    final item = (package.profilesYaml['items'] as List).single as Map;
    expect(item['url'], url);
    expect(item['extra']['total'], total);
    final uid = deriveUnifiedIdentity(1).profileUid;
    expect(package.profilesYaml['current'], uid);
    expect(package.files['profiles/$uid.yaml'], utf8.encode(yaml));
  }

  for (final mode in ['refresh', 'edit', 'commit failure']) {
    test('export started after file swap waits for $mode', () async {
      final rollback = mode == 'commit failure';
      final edit = mode != 'refresh';
      if (rollback) {
        await db.customStatement(
          'CREATE TABLE pending (ref INTEGER REFERENCES profiles(id) '
          'DEFERRABLE INITIALLY DEFERRED)',
        );
        await db.customStatement(
          'CREATE TRIGGER fail_commit AFTER UPDATE ON profiles '
          'BEGIN INSERT INTO pending VALUES (999); END',
        );
      }
      final input = edit
          ? _initial.copyWith(url: 'https://b.invalid')
          : _initial;
      // A second UI request runs in the caller's zone. Launching directly
      // inside onProgress would capture Drift's temporary transaction handle.
      final request = Zone.current.bindCallback(() => backup());
      late Future<Uint8List> result;
      final write = publish(
        input: input,
        edit: edit,
        onProgress: (stage) {
          if (stage == 'installed') {
            expect(source(1).readAsStringSync(), _new);
            result = request();
          }
        },
      );
      if (rollback) {
        await expectLater(
          write,
          throwsA(
            predicate<Object>((e) => e.toString().contains('FOREIGN KEY')),
          ),
        );
      } else {
        await write;
      }
      verify(
        await result,
        yaml: rollback ? _old : _new,
        url: rollback ? _initial.url : input.url,
        total: rollback ? 10 : 20,
      );
    });
  }

  test(
    'a failed restore never lends its Worker archive or file to export',
    () async {
      // A second UI request runs in the caller's zone. Launching directly
      // inside onProgress would capture Drift's temporary transaction handle.
      final request = Zone.current.bindCallback(() => backup());
      late Future<Uint8List> result;
      await expectLater(
        restore(
          fail: true,
          onSwap: () {
            expect(archive.readAsStringSync(), 'uncommitted');
            result = request();
          },
        ),
        throwsStateError,
      );
      verify(await result, yaml: _old, url: _initial.url, total: 10);
    },
  );

  test(
    'source snapshot reserves future IDs without invalidating their update',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      final snapshot = gate.readAllCommitted((revision) async {
        entered.complete();
        await release.future;
        return revision;
      });
      await entered.future;
      final queued = Completer<void>();
      final insert = publish(
        input: _initial.copyWith(id: 2),
        original: null,
        queued: queued.complete,
      );
      await queued.future;
      expect(await source(2).exists(), isFalse);
      release.complete();
      final before = await snapshot;
      await insert;
      expect(
        await gate.readAllCommitted((revision) async => revision),
        greaterThan(before),
      );
      selected = 2;
      final package = const WorkerV1Parser().parse(await backup());
      expect(package.manifest.airports, hasLength(2));
      expect(
        package.profilesYaml['current'],
        deriveUnifiedIdentity(2).profileUid,
      );
      expect(
        package.files['profiles/${deriveUnifiedIdentity(1).profileUid}.yaml'],
        utf8.encode(_old),
      );
      expect(
        package.files['profiles/${deriveUnifiedIdentity(2).profileUid}.yaml'],
        utf8.encode(_new),
      );
    },
  );

  test(
    'stable deleted selection falls back to the surviving profile',
    () async {
      await publish(input: _initial.copyWith(id: 2), original: null);
      await gate.invalidateAndCommit(
        1,
        () => deleteProfileAndOwner(db, home.path, 1),
      );
      expect(selected, 1);
      final package = const WorkerV1Parser().parse(await backup());
      final uid = deriveUnifiedIdentity(2).profileUid;
      expect(package.manifest.airports, hasLength(1));
      expect(package.profilesYaml['current'], uid);
      expect(package.files['profiles/$uid.yaml'], utf8.encode(_new));
    },
  );

  test(
    'invalid Worker path cannot silently discard imported identity',
    () async {
      await Directory(archive.path).create();
      await expectLater(backup(), throwsStateError);
    },
  );

  for (final change in [
    'restore',
    'delete',
    'new id',
    'metadata',
    'selection',
    'missing selection',
    'rollback',
  ]) {
    test('reject $change during unlocked Provider normalization', () async {
      await source(1).writeAsString(_external);
      final cache = File(
        p.join(profiles.path, 'providers', '1', 'proxies', _url.toMd5()),
      );
      await cache.parent.create(recursive: true);
      await cache.writeAsString('opaque');
      if (change == 'selection') {
        await publish(input: _initial.copyWith(id: 2), original: null);
      }
      if (change == 'missing selection') selected = 99;
      var entered = false;
      await expectLater(
        backup(
          whileNormalizing: () async {
            entered = true;
            switch (change) {
              case 'restore':
                await restore();
              case 'delete':
                await gate.invalidateAndCommit(
                  1,
                  () => deleteProfileAndOwner(db, home.path, 1),
                );
              case 'new id':
                await publish(input: _initial.copyWith(id: 2), original: null);
              case 'metadata':
                await writeProfileMetadata(
                  db,
                  _initial,
                  _initial.copyWith(label: 'edited'),
                );
              case 'selection':
                selected = 2;
              case 'missing selection':
                selected = 100;
              case 'rollback':
                await expectLater(restore(fail: true), throwsStateError);
            }
          },
        ).timeout(const Duration(seconds: 5)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'reason',
            contains('retry backup'),
          ),
        ),
      );
      expect(entered, isTrue);
    });
  }

  for (final path in ['.restore-pending', '.source-pending-v1/99']) {
    test('unresolved journal $path blocks export even for absent ID', () async {
      await Directory(p.join(home.path, path)).create(recursive: true);
      await expectLater(backup(), throwsStateError);
    });
  }
}
