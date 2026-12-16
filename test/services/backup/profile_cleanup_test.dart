import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory home;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('profile-cleanup-');
  });

  tearDown(() async {
    await home.delete(recursive: true);
  });

  Future<String> seed(String path) async {
    final file = File(p.joinAll([home.path, ...path.split('/')]));
    await file.parent.create(recursive: true);
    await file.writeAsString('probe');
    return file.path;
  }

  List<String> targets() => profileCacheCleanupTargets(
    home: home.path,
    profileIds: const [1],
    scriptIds: const [2],
  );

  test('a stale ID list cannot schedule source or journal deletion', () async {
    expect(targets(), isEmpty);
    for (final path in [
      'profiles/1.yaml',
      'profiles/3.yaml',
      'profiles/.3.yaml.123.456.staging',
      'profiles/.source-legacy/old',
      '.source-pending-v1/3/plan',
      '.source-scratch-v1/3/old',
      'profiles/providers/1.yaml',
      'profiles/providers/3/nested.yaml',
      'scripts/2.js',
      'scripts/nested/3.js',
    ]) {
      await seed(path);
    }
    final obsolete = [
      await seed('profiles/providers/3.yaml'),
      await seed('scripts/3.js'),
    ];
    expect(targets(), unorderedEquals(obsolete));
  });

  test('cleanup does not traverse a link at any scan boundary', () async {
    final external = Directory(p.join(home.path, 'external'));
    final provider = await seed('external/providers/3.yaml');
    final script = await seed('external/3.js');
    final profiles = Link(p.join(home.path, 'profiles'));
    final scripts = Link(p.join(home.path, 'scripts'));
    await profiles.create(external.path);
    await scripts.create(external.path);
    expect(targets(), isEmpty);
    await profiles.delete();
    await Directory(profiles.path).create();
    await Link(p.join(profiles.path, 'providers')).create(external.path);
    expect(targets(), isEmpty);
    await scripts.delete();
    await Directory(scripts.path).create();
    await Link(p.join(scripts.path, '4.js')).create(external.path);
    expect(targets(), isEmpty);
    expect(await File(provider).readAsString(), 'probe');
    expect(await File(script).readAsString(), 'probe');
  });

  test(
    'startup resolves a deleted selection from committed database order',
    () async {
      final db = Database(NativeDatabase.memory());
      addTearDown(db.close);
      const original = Profile(
        id: 1,
        label: 'A',
        autoUpdateDuration: Duration.zero,
      );
      final second = original.copyWith(id: 9, label: 'B');
      final third = original.copyWith(id: 2, label: 'C');
      await db.profilesDao.setAll([original, second, third]);
      await seed('profiles/1.yaml');
      await expectLater(
        deleteProfileAndOwner(
          db,
          home.path,
          1,
          onProgress: (stage) {
            if (stage == 'committed') throw StateError('before preferences');
          },
        ),
        throwsStateError,
      );
      await recoverProfileSources(db, home.path);
      final rows = await db.profilesDao.query().get();
      expect(rows.map((profile) => profile.id), [9, 2]);
      expect(resolveStartupProfileId(1, rows), 9);
      expect(resolveStartupProfileId(2, rows), 2);
      expect(resolveStartupProfileId(null, rows), isNull);
      expect(resolveStartupProfileId(1, const []), isNull);
    },
  );
}
