import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database db;
  const source = Rule(
    id: 50,
    content: 'domain.example',
    ruleTarget: 'DIRECT',
    ruleAction: RuleAction.DOMAIN,
    order: 'a0',
  );
  final draft = source.copyWith(ruleTarget: 'REJECT');

  Future<List<Rule>> custom(int owner) =>
      db.rulesDao.queryProfileCustomRules(owner).get();
  Future<List<Rule>> added() => db.rulesDao.queryProfileAddedRules(1).get();

  setUp(() async {
    db = Database(NativeDatabase.memory());
    for (final id in [1, 2]) {
      await db.profiles.put(
        Profile(
          id: id,
          autoUpdateDuration: const Duration(days: 1),
        ).toCompanion(),
      );
    }
    await db.rules.put(source.toCompanion());
    for (final (id, scene) in [
      (1, RuleScene.custom),
      (2, RuleScene.custom),
      (1, RuleScene.added),
    ]) {
      await db.profileRuleLinks.put(
        ProfileRuleLink(
          profileId: id,
          ruleId: source.id,
          scene: scene,
          order: source.order,
        ).toCompanion(),
      );
    }
  });
  tearDown(() => db.close());

  test(
    'shared rows split on edit and are collected only after the last unlink',
    () async {
      final saved = await db.rulesDao.saveScopedRule(
        1,
        RuleScene.custom,
        draft,
        previous: source,
      );
      expect(saved.id, isNot(source.id));
      expect(await custom(1), [draft.copyWith(id: saved.id)]);
      expect(await custom(2), [source]);
      expect(await added(), [source]);
      await db.rulesDao.deleteScopedRules(1, RuleScene.added, [source]);
      expect(await added(), isEmpty);
      expect(await custom(2), [source]);
      await db.rulesDao.deleteScopedRules(2, RuleScene.custom, [source]);
      expect((await db.rulesDao.queryAllRules()).single.id, saved.id);
      final restored = await db.rulesDao.saveScopedRule(
        1,
        RuleScene.custom,
        source.copyWith(id: saved.id),
        previous: saved,
      );
      expect(await custom(1), [restored]);
      expect(restored.ruleTarget, 'DIRECT');
    },
  );

  test(
    'reject stale edit, reused id, missing owner and stale batch without partial delete',
    () async {
      final extra = source.copyWith(id: 51, order: 'a1');
      await db.rulesDao.saveScopedRule(
        1,
        RuleScene.custom,
        extra,
        previous: null,
      );
      await expectLater(
        db.rulesDao.saveScopedRule(1, RuleScene.custom, draft, previous: null),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.saveScopedRule(2, RuleScene.added, draft, previous: source),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.saveScopedRule(
          1,
          RuleScene.custom,
          source,
          previous: draft,
        ),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.deleteScopedRules(1, RuleScene.custom, [extra, draft]),
        throwsStateError,
      );
      expect(await custom(1), [source, extra]);
      expect(await custom(2), [source]);
    },
  );

  test('interrupted split and orphan cleanup both roll back', () async {
    await db.customStatement(
      "CREATE TRIGGER fail_replace BEFORE INSERT ON profile_rule_mapping BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    await expectLater(
      db.rulesDao.saveScopedRule(1, RuleScene.custom, draft, previous: source),
      throwsA(anything),
    );
    expect(await custom(1), [source]);
    expect(await db.rulesDao.queryAllRules(), hasLength(1));
    await db.customStatement('DROP TRIGGER fail_replace');
    final saved = await db.rulesDao.saveScopedRule(
      1,
      RuleScene.custom,
      draft,
      previous: source,
    );
    await db.customStatement(
      "CREATE TRIGGER fail_delete BEFORE DELETE ON rules BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    await expectLater(
      db.rulesDao.deleteScopedRules(1, RuleScene.custom, [saved]),
      throwsA(anything),
    );
    expect(await custom(1), [saved]);
    expect(await custom(2), [source]);
  });

  test(
    'quick fill assigns new ownership and rejects changed snapshots',
    () async {
      const foreign = ProxyGroup(
        profileId: 2,
        id: 41,
        name: 'outside',
        type: GroupType.Selector,
      );
      await db.proxyGroups.put(foreign.toCompanion());
      final other = await db.proxyGroupsDao.query(2).get();
      Future<void> fill() => db.setProfileCustomData(
        1,
        [foreign.copyWith(name: 'copy')],
        [draft],
        expectedGroups: [],
        expectedRules: [source],
      );
      await fill();
      expect(await db.proxyGroupsDao.query(2).get(), other);
      final copy = (await db.proxyGroupsDao.query(1).get()).single;
      expect(copy.name, 'copy');
      expect(copy.id, isNot(foreign.id));
      expect(await custom(2), [source]);
      expect(await added(), [source]);
      final replaced = (await custom(1)).single;
      expect(replaced.id, isNot(source.id));
      expect(replaced.ruleTarget, draft.ruleTarget);
      await expectLater(fill(), throwsStateError);
      expect(await custom(1), [replaced]);
    },
  );

  test(
    'late insert and fill cannot revive a deleted owner without foreign keys',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.deleteProfileLifetime(1);
      await expectLater(
        db.rulesDao.saveScopedRule(
          1,
          RuleScene.added,
          draft.copyWith(id: 66),
          previous: null,
        ),
        throwsStateError,
      );
      await expectLater(
        db.setProfileCustomData(
          1,
          [],
          [source],
          expectedGroups: [],
          expectedRules: [],
        ),
        throwsStateError,
      );
      expect(await custom(1), isEmpty);
      expect(await added(), isEmpty);
      expect(await custom(2), [source]);
    },
  );

  test('an old undo cannot resurrect a target removed after editing', () async {
    const group = ProxyGroup(
      id: 40,
      profileId: 1,
      name: 'A',
      type: GroupType.Selector,
    );
    await db.proxyGroups.put(group.toCompanion());
    final a = await db.rulesDao.saveScopedRule(
      1,
      RuleScene.custom,
      source.copyWith(ruleTarget: 'A'),
      previous: source,
    );
    final edit = await db.rulesDao.saveCustomEdit(
      1,
      a.copyWith(ruleTarget: 'DIRECT'),
      a,
    );
    final original = await db.proxyGroupsDao.query(1).get();
    expect(await db.proxyGroupsDao.deleteGroup(1, original.single), isTrue);
    await db.rulesDao.undoCustomEdit(1, a, edit);
    expect(await custom(1), [edit.saved]);
    await expectLater(
      db.rulesDao.saveCustomEdit(1, a, edit.saved, expectedGroups: original),
      throwsStateError,
    );
    await expectLater(
      db.proxyGroupsDao.saveGroup(
        1,
        group,
        original: null,
        expectedGroups: original,
      ),
      throwsStateError,
    );
  });

  test(
    'undo after refill is superseded while unchanged edits still restore',
    () async {
      final edit = await db.rulesDao.saveCustomEdit(1, draft, source);
      await db.rulesDao.undoCustomEdit(1, source, edit);
      final original = (await custom(1)).single;
      expect(original.ruleTarget, 'DIRECT');
      final second = await db.rulesDao.saveCustomEdit(
        1,
        original.copyWith(ruleTarget: 'REJECT'),
        original,
      );
      await db.setProfileCustomData(
        1,
        [],
        [draft],
        expectedGroups: [],
        expectedRules: [second.saved],
      );
      final filled = await custom(1);
      await db.rulesDao.undoCustomEdit(1, original, second);
      expect(await custom(1), filled);
      expect(await db.rulesDao.queryAllRules(), hasLength(2));
      expect(await custom(2), [source]);
    },
  );

  test('a shared disabled added rule remains hidden after an edit', () async {
    await db.profileRuleLinks.put(
      const ProfileRuleLink(ruleId: 50).toCompanion(),
    );
    await db.profileRuleLinks.put(
      const ProfileRuleLink(
        profileId: 1,
        ruleId: 50,
        scene: RuleScene.disabled,
      ).toCompanion(),
    );
    expect(await db.rulesDao.queryAddedRules(1).get(), isEmpty);
    final saved = await db.rulesDao.saveScopedRule(
      1,
      RuleScene.added,
      draft,
      previous: source,
    );
    expect(saved.id, isNot(source.id));
    expect(await db.rulesDao.queryAddedRules(1).get(), isEmpty);
    expect(
      (await db.rulesDao.queryProfileDisabledRules(1).get()).map(
        (item) => item.id,
      ),
      unorderedEquals([50, saved.id]),
    );
    expect(await custom(2), [source]);
  });
}
