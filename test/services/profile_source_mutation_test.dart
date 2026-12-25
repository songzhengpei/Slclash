import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:path/path.dart' as p;

import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('profile source and metadata commit', () {
    late Directory home;
    late File target;
    late Database db;
    late String owner;
    const initial = Profile(
      id: 1,
      label: 'original',
      url: 'https://a.invalid',
      autoUpdateDuration: Duration(hours: 24),
      subscriptionInfo: SubscriptionInfo(total: 12),
      selectedMap: {'group': 'choice'},
      computedSelectedMap: {'group': 'computed'},
    );
    final edited = initial.copyWith(
      url: 'https://b.invalid',
      label: 'edited',
      autoUpdate: false,
      autoUpdateDuration: const Duration(hours: 4),
      selectedMap: {'group': 'stale'},
    );

    setUp(() async {
      home = await Directory.systemTemp.createTemp('profile-commit-');
      target = File(p.join(home.path, 'profiles', '1.yaml'));
      await target.parent.create();
      await target.writeAsString('A');
      db = Database(NativeDatabase.memory());
      await db.customStatement('PRAGMA foreign_keys = ON');
      await db.into(db.profiles).insert(initial.toCompanion());
      owner = await captureProfileOwner(home.path, initial.id);
    });
    tearDown(() async {
      await db.close();
      await home.delete(recursive: true);
    });

    Future<Profile> publish(Profile input, {bool edit = true}) async {
      final bytes = Uint8List.fromList('B'.codeUnits);
      final staged = await stageProfileFile(
        targetPath: target.path,
        bytes: bytes,
        validate: (_) async => '',
      );
      try {
        return await commitProfileSource(
          db: db,
          target: target,
          staged: staged,
          bytes: bytes,
          input: input,
          original: initial,
          edit: edit,
          response: ProfileSourceResponse(
            bytes: bytes,
            subscriptionInfo: null,
            fallbackLabel: null,
          ),
        );
      } finally {
        await staged.dispose();
      }
    }

    test('selection changes only its group and never follows a reused id', () async {
      Map<String, String>? published;
      Future<void> confirm(Map<String, String> choices) =>
          commitConfirmedSelections(
            db: db,
            home: home.path,
            profileId: 1,
            owner: owner,
            choices: choices,
            publish: (value) => published = value,
          );
      await confirm({'manual': 'B', 'pin': ''});
      final row = await db.profilesDao.query().getSingle();
      expect(row.selectedMap, {...initial.selectedMap, 'manual': 'B', 'pin': ''});
      expect(published, row.selectedMap);
      expect(row.url, initial.url);
      await writeProfileMetadata(db, initial, initial.copyWith(
        selectedMap: {'manual': 'A'}, label: 'new',
      ));
      expect((await db.profilesDao.query().getSingle()).selectedMap, row.selectedMap);
      await invalidateProfileOwner(home.path, 1);
      await captureProfileOwner(home.path, 1);
      published = null;
      await confirm({'manual': 'C'});
      expect(published, isNull);
      expect((await db.profilesDao.query().getSingle()).selectedMap, row.selectedMap);
    });

    test('failed selection mirror cannot publish an uncommitted map', () async {
      await db.customStatement(
        'CREATE TRIGGER reject_choice AFTER UPDATE ON profiles '
        "BEGIN SELECT RAISE(ABORT, 'failure'); END",
      );
      var published = false;
      await expectLater(commitConfirmedSelections(
        db: db,
        home: home.path,
        profileId: 1,
        owner: owner,
        choices: {'group': 'B'},
        publish: (_) => published = true,
      ), throwsA(isA<Exception>()));
      expect(published, isFalse);
      expect((await db.profilesDao.query().getSingle()).selectedMap, initial.selectedMap);
    });

    for (final deferred in [false, true]) {
      test(
        'SQLite failure preserves source, row and owner (deferred=$deferred)',
        () async {
          if (deferred) {
            await db.customStatement(
              'CREATE TABLE pending (ref INTEGER REFERENCES profiles(id) '
              'DEFERRABLE INITIALLY DEFERRED)',
            );
            await db.customStatement(
              'CREATE TRIGGER fail_commit AFTER UPDATE ON profiles '
              'BEGIN INSERT INTO pending VALUES (999); END',
            );
          } else {
            await db.customStatement(
              'CREATE TRIGGER fail_write BEFORE UPDATE ON profiles '
              "BEGIN SELECT RAISE(ABORT, 'write refused'); END",
            );
          }
          await expectLater(
            publish(edited),
            throwsA(
              predicate<Object>(
                (e) => e.toString().contains(
                  deferred ? 'FOREIGN KEY' : 'write refused',
                ),
              ),
            ),
          );
          expect(await target.readAsString(), 'A');
          expect(await db.profilesDao.query().getSingle(), initial);
          expect(await captureProfileOwner(home.path, 1), owner);
          expect(target.parent.listSync().map((entry) => entry.path), [
            target.path,
          ]);
        },
      );
    }

    test(
      'edited URL and flags commit together without stale selections or quota',
      () async {
        final published = await publish(edited);
        final row = await db.profilesDao.query().getSingle();
        expect(row.url, edited.url);
        expect(row.label, edited.label);
        expect(row.autoUpdate, isFalse);
        expect(row.autoUpdateDuration, edited.autoUpdateDuration);
        expect(row.selectedMap, isEmpty);
        expect(row.computedSelectedMap, isEmpty);
        expect(row.subscriptionInfo, isNull);
        expect(row.lastUpdateDate, isNotNull);
        expect(published.copyWith(lastUpdateDate: row.lastUpdateDate), row);
        expect(await target.readAsString(), 'B');
        expect(await captureProfileOwner(home.path, 1), isNot(owner));
        await expectLater(
          publish(initial, edit: false),
          throwsA(isA<ProfileSourceMutationSuperseded>()),
        );
        expect(await target.readAsString(), 'B');
        expect(await db.profilesDao.query().getSingle(), row);
      },
    );

    test('same-owner refresh keeps confirmed choices and computed cache', () async {
      final refreshed = await publish(
        initial.copyWith(
          selectedMap: {'group': 'stale'},
          computedSelectedMap: {'group': 'stale'},
        ),
        edit: false,
      );
      expect(await captureProfileOwner(home.path, 1), owner);
      expect(refreshed.selectedMap, initial.selectedMap);
      expect(refreshed.computedSelectedMap, initial.computedSelectedMap);
      final row = await db.profilesDao.query().getSingle();
      expect(row.selectedMap, initial.selectedMap);
      expect(row.computedSelectedMap, initial.computedSelectedMap);
    });

    test('same-named group cannot inherit a late selection across URLs', () async {
      await publish(edited);
      await commitConfirmedSelections(
        db: db,
        home: home.path,
        profileId: 1,
        owner: owner,
        choices: {'group': 'late'},
        publish: (_) => fail('a retired source must not publish'),
      );
      await writeProfileMetadata(
        db,
        initial,
        initial.copyWith(computedSelectedMap: {'group': 'old'}),
      );
      final row = await db.profilesDao.query().getSingle();
      expect(row.selectedMap, isEmpty);
      expect(row.computedSelectedMap, isEmpty);
    });

    test(
      'a delayed metadata write cannot replace B with A or revive a deletion',
      () async {
        final reached = Completer<void>();
        final release = Completer<void>();
        final change = db.transaction(() async {
          await db
              .update(db.profiles)
              .write(
                edited
                    .copyWith(
                      subscriptionInfo: const SubscriptionInfo(total: 44),
                      lastUpdateDate: DateTime.fromMillisecondsSinceEpoch(
                        2000000,
                      ),
                    )
                    .toCompanion(),
              );
          reached.complete();
          await release.future;
        });
        await reached.future;
        final selection = initial.copyWith(selectedMap: {'group': 'new'});
        final delayed = writeProfileMetadata(db, initial, selection);
        release.complete();
        await change;
        await delayed;
        final row = await db.profilesDao.query().getSingle();
        expect(row.url, edited.url);
        expect(row.label, edited.label);
        expect(row.autoUpdate, isFalse);
        expect(row.subscriptionInfo?.total, 44);
        expect(row.lastUpdateDate?.millisecondsSinceEpoch, 2000000);
        expect(applyProfileForm(row, initial), isNull);
        await deleteProfileAndOwner(db, home.path, 1);
        await writeProfileMetadata(db, row, row.copyWith(label: 'late'));
        expect(await db.profilesDao.query().get(), isEmpty);
        expect(await captureProfileOwner(home.path, 1), isNot(owner));
      },
    );

    test(
      'a stale form edits labels without rewinding source or selection',
      () async {
        final updated = initial.copyWith(
          subscriptionInfo: const SubscriptionInfo(total: 99),
          selectedMap: {'group': 'latest'},
          lastUpdateDate: DateTime.fromMillisecondsSinceEpoch(3000000),
        );
        await db.update(db.profiles).write(updated.toCompanion());
        final form = initial.copyWith(label: 'renamed', autoUpdate: false);
        final merged = applyProfileForm(updated, form)!;
        expect(merged, updated.copyWith(label: 'renamed', autoUpdate: false));
        await writeProfileMetadata(db, initial, form);
        expect(await db.profilesDao.query().getSingle(), merged);
      },
    );

    test('a failed delete restores the original owner and row', () async {
      await db.customStatement(
        'CREATE TRIGGER fail_delete BEFORE DELETE ON profiles '
        "BEGIN SELECT RAISE(ABORT, 'delete refused'); END",
      );
      await expectLater(
        deleteProfileAndOwner(db, home.path, 1),
        throwsA(
          predicate<Object>((e) => e.toString().contains('delete refused')),
        ),
      );
      expect(await db.profilesDao.query().getSingle(), initial);
      expect(await captureProfileOwner(home.path, 1), owner);
      expect(await target.readAsString(), 'A');
    });

    test('same URL refresh retains owner and concurrent metadata', () async {
      final current = initial.copyWith(label: 'new label', autoUpdate: false);
      await db.update(db.profiles).write(current.toCompanion());
      final published = await publish(initial, edit: false);
      expect(published.label, current.label);
      expect(published.autoUpdate, current.autoUpdate);
      expect(await target.readAsString(), 'B');
      expect(await captureProfileOwner(home.path, 1), owner);
    });

    test(
      'prunes only stale selectedMap entries after confirmed non-empty groups',
      () async {
        const seeded = {
          'Edge 01': '低倍率',
          'Edge 02': '⚡ E02 · 自动去广告',
          'Edge 03': '新加坡',
          'DeletedGroup': '旧节点',
          'ResetDefault': '',
          'UnresolvedGroup': '节点A',
        };
        await db.update(db.profiles).write(
          const ProfilesCompanion(selectedMap: Value(seeded)),
        );
        final runtimeGroups = [
          const Group(
            type: GroupType.Selector,
            name: 'Edge 01',
            all: [
              Proxy(name: '⚡ E01 · 自动主力', type: 'Fallback'),
              Proxy(name: '香港', type: 'Shadowsocks'),
            ],
          ),
          const Group(
            type: GroupType.Selector,
            name: 'Edge 02',
            all: [
              Proxy(name: '⚡ E02 · 自动去广告', type: 'Fallback'),
              Proxy(name: '新加坡', type: 'Shadowsocks'),
            ],
          ),
          const Group(
            type: GroupType.Fallback,
            name: '⚡ E02 · 自动去广告',
            hidden: true,
            all: [Proxy(name: '新加坡', type: 'Shadowsocks')],
          ),
          const Group(
            type: GroupType.Selector,
            name: 'Edge 03',
            all: [Proxy(name: '新加坡', type: 'Shadowsocks')],
          ),
          const Group(
            type: GroupType.Selector,
            name: 'ResetDefault',
            all: [Proxy(name: 'DIRECT', type: 'Direct')],
          ),
          const Group(
            type: GroupType.Selector,
            name: 'UnresolvedGroup',
            all: [Proxy(name: 'COMPATIBLE', type: 'Direct')],
          ),
        ];

        // Empty runtime groups (e.g. failed activation) must never prune.
        Map<String, String>? published;
        expect(
          await pruneConfirmedSelections(
            db: db,
            home: home.path,
            profileId: 1,
            owner: owner,
            groups: const [],
            publish: (value) => published = value,
          ),
          isEmpty,
        );
        expect(published, isNull);
        expect((await db.profilesDao.query().getSingle()).selectedMap, seeded);

        // Confirmed non-empty groups prune only deleted groups and missing
        // members while keeping valid selections, hidden subgroup choices,
        // explicit default resets, and COMPATIBLE-only unresolved groups.
        final removed = await pruneConfirmedSelections(
          db: db,
          home: home.path,
          profileId: 1,
          owner: owner,
          groups: runtimeGroups,
          publish: (value) => published = value,
        );
        expect(removed, unorderedEquals(['Edge 01', 'DeletedGroup']));
        const expected = {
          'Edge 02': '⚡ E02 · 自动去广告',
          'Edge 03': '新加坡',
          'ResetDefault': '',
          'UnresolvedGroup': '节点A',
        };
        expect(published, expected);
        expect((await db.profilesDao.query().getSingle()).selectedMap, expected);
      },
    );

    test(
      'failed DB write or retired owner cannot mutate persisted selectedMap',
      () async {
        const seeded = {'Edge 01': '低倍率', 'Edge 03': '新加坡'};
        await db.update(db.profiles).write(
          const ProfilesCompanion(selectedMap: Value(seeded)),
        );
        const groups = [
          Group(
            type: GroupType.Selector,
            name: 'Edge 01',
            all: [Proxy(name: '⚡ E01 · 自动主力', type: 'Fallback')],
          ),
          Group(
            type: GroupType.Selector,
            name: 'Edge 03',
            all: [Proxy(name: '新加坡', type: 'Shadowsocks')],
          ),
        ];

        await db.customStatement(
          'CREATE TRIGGER reject_prune AFTER UPDATE ON profiles '
          "BEGIN SELECT RAISE(ABORT, 'prune refused'); END",
        );
        var published = false;
        await expectLater(
          pruneConfirmedSelections(
            db: db,
            home: home.path,
            profileId: 1,
            owner: owner,
            groups: groups,
            publish: (_) => published = true,
          ),
          throwsA(isA<Exception>()),
        );
        expect(published, isFalse);
        expect((await db.profilesDao.query().getSingle()).selectedMap, seeded);

        await db.customStatement('DROP TRIGGER reject_prune');
        await invalidateProfileOwner(home.path, 1);
        await captureProfileOwner(home.path, 1);
        expect(
          await pruneConfirmedSelections(
            db: db,
            home: home.path,
            profileId: 1,
            owner: owner,
            groups: groups,
            publish: (_) => published = true,
          ),
          isEmpty,
        );
        expect(published, isFalse);
        expect((await db.profilesDao.query().getSingle()).selectedMap, seeded);
      },
    );
  });

  group('ProfileSourceMutationOwner', () {
    test('late older request cannot overwrite a newer request', () async {
      final owner = ProfileSourceMutationOwner();
      final first = owner.begin(1);
      final second = owner.begin(1);
      var source = '';

      final secondOutcome = await owner.commit(second, () async {
        source = 'second';
      });
      final firstOutcome = await owner.commit(first, () async {
        source = 'first';
      });

      expect(secondOutcome, ProfileSourceMutationOutcome.committed);
      expect(firstOutcome, ProfileSourceMutationOutcome.superseded);
      expect(source, 'second');
    });

    test('newer request waits for an already active commit', () async {
      final owner = ProfileSourceMutationOwner();
      final first = owner.begin(1);
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      final order = <String>[];

      final firstCommit = owner.commit(first, () async {
        order.add('first-start');
        firstEntered.complete();
        await releaseFirst.future;
        order.add('first-end');
      });
      await firstEntered.future;
      final second = owner.begin(1);
      final secondCommit = owner.commit(second, () async {
        order.add('second');
      });

      await Future<void>.delayed(Duration.zero);
      expect(order, ['first-start']);
      releaseFirst.complete();

      expect(await firstCommit, ProfileSourceMutationOutcome.committed);
      expect(await secondCommit, ProfileSourceMutationOutcome.committed);
      expect(order, ['first-start', 'first-end', 'second']);
    });

    test('different profile ids have independent commit gates', () async {
      final owner = ProfileSourceMutationOwner();
      final releaseA = Completer<void>();
      final aEntered = Completer<void>();
      var bCommitted = false;

      final aCommit = owner.commit(owner.begin(1), () async {
        aEntered.complete();
        await releaseA.future;
      });
      await aEntered.future;
      final bCommit = owner.commit(owner.begin(2), () async {
        bCommitted = true;
      });

      await bCommit;
      expect(bCommitted, isTrue);
      expect(releaseA.isCompleted, isFalse);
      releaseA.complete();
      await aCommit;
    });

    test('delete invalidates a request still outside commit', () async {
      final owner = ProfileSourceMutationOwner();
      final old = owner.begin(1);
      var exists = true;

      await owner.invalidateAndCommit(1, () async {
        exists = false;
      });
      final oldOutcome = await owner.commit(old, () async {
        exists = true;
      });

      expect(oldOutcome, ProfileSourceMutationOutcome.superseded);
      expect(exists, isFalse);
    });

    test('delete waits behind an active commit and wins finally', () async {
      final owner = ProfileSourceMutationOwner();
      final entered = Completer<void>();
      final release = Completer<void>();
      var exists = false;

      final update = owner.commit(owner.begin(1), () async {
        entered.complete();
        await release.future;
        exists = true;
      });
      await entered.future;
      final deletion = owner.invalidateAndCommit(1, () async {
        exists = false;
      });
      await Future<void>.delayed(Duration.zero);
      expect(exists, isFalse);

      release.complete();
      await update;
      await deletion;
      expect(exists, isFalse);
    });

    test('pre-delete token stays stale in a recreated lifetime', () async {
      final owner = ProfileSourceMutationOwner();
      final old = owner.begin(1);
      await owner.invalidateAndCommit(1, () async {});
      final recreated = owner.begin(1);
      var source = '';

      expect(
        await owner.commit(old, () async => source = 'old'),
        ProfileSourceMutationOutcome.superseded,
      );
      expect(
        await owner.commit(recreated, () async => source = 'recreated'),
        ProfileSourceMutationOutcome.committed,
      );
      expect(source, 'recreated');
    });

    test(
      'restore-style commit invalidates only its affected profiles',
      () async {
        final owner = ProfileSourceMutationOwner();
        final oldA = owner.begin(1);
        final oldB = owner.begin(2);
        final unrelated = owner.begin(3);
        var restored = false;

        await owner.invalidateAndCommitAll({1, 2}, () async {
          restored = true;
        });

        expect(restored, isTrue);
        expect(
          await owner.commit(oldA, () async {}),
          ProfileSourceMutationOutcome.superseded,
        );
        expect(
          await owner.commit(oldB, () async {}),
          ProfileSourceMutationOutcome.superseded,
        );
        expect(
          await owner.commit(unrelated, () async {}),
          ProfileSourceMutationOutcome.committed,
        );
      },
    );
    test('replacement fences new ids and rejects old-row work', () async {
      final owner = ProfileSourceMutationOwner();
      final entered = Completer<void>();
      final release = Completer<void>();
      final events = <String>[];
      final replacing = owner.invalidateAndCommitAll({1}, () async {
        entered.complete();
        await release.future;
        events.add('restore');
      }, replaceAll: true);
      await entered.future;
      final newId = owner.commit(owner.begin(2), () async => events.add('new'));
      final sameId = owner.commit(
        owner.begin(1),
        () async => events.add('stale'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);
      release.complete();
      await replacing;
      expect(await newId, ProfileSourceMutationOutcome.committed);
      expect(await sameId, ProfileSourceMutationOutcome.superseded);
      expect(events, ['restore', 'new']);
    });

    test(
      'disjoint restores serialize but independent source writes proceed',
      () async {
        final owner = ProfileSourceMutationOwner();
        final release = Completer<void>();
        final entered = Completer<void>();
        final events = <String>[];
        final first = owner.invalidateAndCommitAll({1}, () async {
          entered.complete();
          await release.future;
          events.add('first');
        });
        await entered.future;
        final second = owner.invalidateAndCommitAll({
          2,
        }, () async => events.add('second'));
        await owner.commit(
          owner.begin(3),
          () async => events.add('independent'),
        );
        expect(events, ['independent']);
        release.complete();
        await Future.wait([first, second]);
        expect(events, ['independent', 'first', 'second']);
      },
    );
  });
}
