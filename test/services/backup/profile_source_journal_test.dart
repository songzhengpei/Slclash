import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _LostReplyDatabase extends Database {
  _LostReplyDatabase(File file) : super(NativeDatabase(file));

  bool loseReply = false;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) async {
    final result = await super.transaction(action, requireNew: requireNew);
    if (loseReply) {
      loseReply = false;
      throw StateError('lost COMMIT response');
    }
    return result;
  }
}

void main() {
  const initial = Profile(
    id: 7,
    label: 'A',
    url: 'https://a.invalid',
    autoUpdateDuration: Duration(hours: 24),
  );
  final changed = initial.copyWith(label: 'B', url: 'https://b.invalid');
  late Directory home;
  late File sql;
  late File yaml;
  late File marker;
  late File prior;
  late String owner;
  late _LostReplyDatabase db;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('source-journal-');
    sql = File(p.join(home.path, 'db.sqlite'));
    yaml = File(p.join(home.path, 'profiles', '7.yaml'));
    marker = profileOwnerFile(home.path, 7);
    prior = File(p.join(home.path, '.source-pending-v1', '7', 'old'));
    await yaml.parent.create();
    await yaml.writeAsString('A');
    db = _LostReplyDatabase(sql);
    await db.into(db.profiles).insert(initial.toCompanion());
    owner = await captureProfileOwner(home.path, 7);
  });

  tearDown(() async {
    await db.close();
    await home.delete(recursive: true);
  });

  Future<void> reopen() async {
    await db.close();
    db = _LostReplyDatabase(sql);
    await recoverProfileSources(db, home.path);
  }

  Future<Profile> publish({
    Profile? original = initial,
    Profile? input,
    void Function(String)? onProgress,
  }) async {
    final bytes = Uint8List.fromList('B'.codeUnits);
    final staged = await stageProfileFile(
      targetPath: yaml.path,
      bytes: bytes,
      validate: (_) async => '',
    );
    try {
      return await commitProfileSource(
        db: db,
        target: yaml,
        staged: staged,
        bytes: bytes,
        input: input ?? changed,
        original: original,
        edit: true,
        onProgress: onProgress,
      );
    } finally {
      await staged.dispose();
    }
  }

  void stopAfterCommit(String stage) {
    if (stage == 'committed') throw StateError('process ended');
  }

  for (final stage in ['prepared', 'owner-removed', 'installed']) {
    test('failed replacement at $stage recovers all old values', () async {
      await expectLater(
        publish(
          onProgress: (event) {
            if (stage == event) throw StateError('interrupt');
          },
        ),
        throwsStateError,
      );
      await reopen();
      await reopen();
      expect(await db.profilesDao.query().getSingle(), initial);
      expect(await yaml.readAsString(), 'A');
      expect(await marker.readAsString(), owner);
      await requireSettledProfileSources(home.path);
    });
  }

  test('lost COMMIT reply still exposes the committed source', () async {
    db.loseReply = true;
    final result = await publish();
    expect(result.url, changed.url);
    expect(await yaml.readAsString(), 'B');
    expect(await marker.readAsString(), isNot(owner));
    await requireSettledProfileSources(home.path);
  });

  test('no owner is minted between COMMIT and recovery', () async {
    await expectLater(publish(onProgress: stopAfterCommit), throwsStateError);
    expect(await marker.exists(), isFalse);
    await expectLater(captureProfileOwner(home.path, 7), throwsStateError);
    await expectLater(
      deleteProfileAndOwner(db, home.path, 7),
      throwsStateError,
    );
    await expectLater(publish(), throwsStateError);
    await expectLater(
      requireSettledProfileSources(home.path),
      throwsStateError,
    );
    await requireSettledProfileSource(home.path, 8);
    await reopen();
    final next = await marker.readAsString();
    expect(next, isNot(owner));
    await reopen();
    expect(await marker.readAsString(), next);
    expect((await db.profilesDao.query().getSingle()).url, changed.url);
    expect(await yaml.readAsString(), 'B');
  });

  test('same URL keeps the owner across interrupted cleanup', () async {
    await expectLater(
      publish(
        input: initial,
        onProgress: (stage) {
          if (stage == 'retired') throw StateError('interrupt');
        },
      ),
      throwsStateError,
    );
    await reopen();
    await reopen();
    expect(await yaml.readAsString(), 'B');
    expect(await marker.readAsString(), owner);
    expect((await db.profilesDao.query().getSingle()).url, initial.url);
  });

  test('deletion rollback then committed deletion and id reuse', () async {
    await expectLater(
      deleteProfileAndOwner(
        db,
        home.path,
        7,
        onProgress: (stage) {
          if (stage == 'installed') throw StateError('interrupt');
        },
      ),
      throwsStateError,
    );
    expect(await yaml.readAsString(), 'A');
    expect(await marker.readAsString(), owner);
    await expectLater(
      deleteProfileAndOwner(db, home.path, 7, onProgress: stopAfterCommit),
      throwsStateError,
    );
    await reopen();
    await reopen();
    expect(await yaml.exists(), isFalse);
    expect(await db.profilesDao.query().get(), isEmpty);
    final retired = await marker.readAsString();
    expect(retired, isNot(owner));
    await expectLater(
      publish(
        original: null,
        onProgress: (stage) {
          if (stage == 'installed') throw StateError('interrupt');
        },
      ),
      throwsStateError,
    );
    expect(await yaml.exists(), isFalse);
    expect(await marker.readAsString(), retired);
    await publish(original: null);
    expect(await marker.readAsString(), isNot(anyOf(owner, retired)));
    expect(await yaml.readAsString(), 'B');
  });

  test('an unacknowledged first import can be reopened twice', () async {
    await db.deleteProfileLifetime(7);
    await yaml.delete();
    await marker.delete();
    await expectLater(
      publish(original: null, onProgress: stopAfterCommit),
      throwsStateError,
    );
    await reopen();
    await reopen();
    expect(await yaml.readAsString(), 'B');
    expect((await db.profilesDao.query().getSingle()).url, changed.url);
    expect(await marker.readAsString(), isNot(owner));
  });

  test(
    'receipt mismatch blocks recovery without consuming either copy',
    () async {
      await expectLater(publish(onProgress: stopAfterCommit), throwsStateError);
      await db.customStatement(
        "UPDATE profile_source_commit_v1 SET digest='different' WHERE profile_id=7",
      );
      await expectLater(reopen(), throwsStateError);
      await expectLater(reopen(), throwsStateError);
      expect(await prior.readAsString(), 'A');
      expect(await yaml.readAsString(), 'B');
      expect(await marker.exists(), isFalse);
      await expectLater(
        requireSettledProfileSources(home.path),
        throwsStateError,
      );
    },
  );

  test(
    'rollback preserves conflicting data and resumes when repaired',
    () async {
      await expectLater(
        publish(
          onProgress: (stage) {
            if (stage == 'installed') {
              yaml.writeAsStringSync('third writer');
              throw StateError('failed transaction');
            }
          },
        ),
        throwsA(isA<ProfileSourceRollbackFailure>()),
      );
      await expectLater(reopen(), throwsStateError);
      expect(await prior.readAsString(), 'A');
      expect(await yaml.readAsString(), 'third writer');
      expect(await marker.exists(), isFalse);
      await yaml.writeAsString('B');
      await reopen();
      await reopen();
      expect(await yaml.readAsString(), 'A');
      expect(await marker.readAsString(), owner);
      expect(await db.profilesDao.query().getSingle(), initial);
    },
  );

  test('a pending full restore prevents a conflicting write', () async {
    await Directory(p.join(home.path, '.restore-pending')).create();
    await expectLater(publish(), throwsStateError);
    await expectLater(
      deleteProfileAndOwner(db, home.path, 7),
      throwsStateError,
    );
    expect(await yaml.readAsString(), 'A');
    expect(await marker.readAsString(), owner);
  });

  test('missing receipt cannot decide the transaction outcome', () async {
    await expectLater(publish(onProgress: stopAfterCommit), throwsStateError);
    await db.customStatement('DELETE FROM profile_source_commit_v1');
    await expectLater(reopen(), throwsStateError);
    expect(await prior.readAsString(), 'A');
    expect(await yaml.readAsString(), 'B');
    await expectLater(captureProfileOwner(home.path, 7), throwsStateError);
  });

  test('a missing or corrupt undo copy never replaces the candidate', () async {
    await expectLater(
      publish(
        onProgress: (stage) {
          if (stage == 'installed') {
            prior.writeAsStringSync('corrupt');
            throw StateError('interrupt');
          }
        },
      ),
      throwsA(isA<ProfileSourceRollbackFailure>()),
    );
    await expectLater(reopen(), throwsStateError);
    expect(await yaml.readAsString(), 'B');
    expect(await prior.readAsString(), 'corrupt');
    await prior.delete();
    await expectLater(reopen(), throwsStateError);
    expect(await yaml.readAsString(), 'B');
    expect(await marker.exists(), isFalse);
  });

  for (final changedStage in [false, true]) {
    test(
      'only a matching private stage may be removed ($changedStage)',
      () async {
        final bytes = Uint8List.fromList('B'.codeUnits);
        final staged = await stageProfileFile(
          targetPath: yaml.path,
          bytes: bytes,
          validate: (_) async => '',
        );
        final candidate = File(staged.stagingPath);
        final unrelated = File(p.join(yaml.parent.path, '.7.yaml.1.1.staging'));
        await unrelated.writeAsBytes(bytes);
        await expectLater(
          commitProfileSource(
            db: db,
            target: yaml,
            staged: staged,
            bytes: bytes,
            input: changed,
            original: initial,
            edit: true,
            onProgress: (stage) {
              if (stage == 'owner-removed') {
                if (changedStage) candidate.writeAsStringSync('foreign');
                throw StateError('interrupt');
              }
            },
          ),
          throwsStateError,
        );
        await reopen();
        expect(await unrelated.readAsString(), 'B');
        expect(await candidate.exists(), changedStage);
        if (changedStage) expect(await candidate.readAsString(), 'foreign');
        expect(await marker.readAsString(), owner);
        expect(await yaml.readAsString(), 'A');
      },
    );
  }

  test('a stage belonging to another target cannot be installed', () async {
    final other = File(p.join(yaml.parent.path, '8.yaml'));
    final bytes = Uint8List.fromList('B'.codeUnits);
    final staged = await stageProfileFile(
      targetPath: other.path,
      bytes: bytes,
      validate: (_) async => '',
    );
    await expectLater(
      commitProfileSource(
        db: db,
        target: yaml,
        staged: staged,
        bytes: bytes,
        input: changed,
        original: initial,
        edit: true,
      ),
      throwsStateError,
    );
    expect(await File(staged.stagingPath).exists(), isTrue);
    expect(await other.exists(), isFalse);
    expect(await yaml.readAsString(), 'A');
    expect(await marker.readAsString(), owner);
  });

  test('cleanup refuses unexpected scratch content', () async {
    final file = File(p.join(home.path, '.source-scratch-v1', '7', 'foreign'));
    await file.parent.create(recursive: true);
    await file.writeAsString('not ours');
    await expectLater(reopen(), throwsStateError);
    expect(await file.readAsString(), 'not ours');
    expect(await marker.readAsString(), owner);
    expect(await yaml.readAsString(), 'A');
  });
}
