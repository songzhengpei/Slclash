import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database db;
  const oldName = r'Old"\/组';
  const newName = r'New\"组';
  const icon = 'https://example.invalid/test.png';
  const original = ProxyGroup(
    profileId: 1,
    id: 11,
    name: oldName,
    type: GroupType.Selector,
    order: 'a0',
    proxies: ['DIRECT'],
  );
  const parent = ProxyGroup(
    profileId: 1,
    id: 12,
    name: 'parent',
    type: GroupType.Selector,
    order: 'a1',
    proxies: [oldName, 'prefix$oldName', 'DIRECT', oldName],
    use: [oldName],
    filter: oldName,
  );
  final draft = original.copyWith(name: newName, icon: icon);
  late List<ProxyGroup> foreign;
  Future<List<Rule>> custom(int profile) =>
      db.rulesDao.queryProfileCustomRules(profile).get();
  Future<List<ProxyGroup>> groups(int profile) =>
      db.proxyGroupsDao.query(profile).get();
  Future<Set<int>?> rename() =>
      db.proxyGroupsDao.saveGroup(1, draft, original: original);

  setUp(() async {
    db = Database(NativeDatabase.memory());
    for (final profileId in [1, 2]) {
      await db.profiles.put(
        Profile(
          id: profileId,
          label: 'fixture-$profileId',
          url: 'https://example.invalid/$profileId',
          autoUpdateDuration: const Duration(hours: 1),
        ).toCompanion(),
      );
      for (final group in [original, parent]) {
        await db.proxyGroups.put(
          group
              .copyWith(
                profileId: profileId,
                id: group.id + (profileId - 1) * 10,
              )
              .toCompanion(),
        );
      }
    }
    foreign = await groups(2);
    for (final id in [31, 32, 33]) {
      await db.rules.put(
        Rule(
          id: id,
          ruleAction: RuleAction.DOMAIN,
          content: 'example.invalid',
          ruleTarget: oldName,
        ).toCompanion(),
      );
      await db.profileRuleLinks.put(
        ProfileRuleLink(
          profileId: 1,
          ruleId: id,
          scene: id == 33 ? RuleScene.added : RuleScene.custom,
          order: 'a$id',
        ).toCompanion(),
      );
    }
    // A restored mapping can share a rule between two profiles.
    await db.profileRuleLinks.put(
      const ProfileRuleLink(
        profileId: 2,
        ruleId: 32,
        scene: RuleScene.custom,
        order: 'b01',
      ).toCompanion(),
    );
  });
  tearDown(() => db.close());

  test(
    'rename is exact, ordered and limited to owned group and custom targets',
    () async {
      expect(await rename(), {31, 32});
      expect(await groups(1), [
        draft,
        parent.copyWith(
          proxies: [newName, 'prefix$oldName', 'DIRECT', newName],
        ),
      ]);
      final rules = await custom(1);
      expect(rules.map((rule) => rule.ruleTarget), [newName, newName]);
      expect(rules.map((rule) => rule.order), ['a31', 'a32']);
      expect(rules.first.id, 31);
      expect(rules.last.id, isNot(32));
      expect((await custom(2)).single.ruleTarget, oldName);
      expect((await custom(2)).single.id, 32);
      expect(
        (await db.rulesDao.queryProfileAddedRules(1).get()).single.ruleTarget,
        oldName,
      );
      expect(await groups(2), foreign);
      expect(await db.iconRecordsDao.get(icon), isNotNull);

      // A late drag updates only order, never copies the former name or members.
      await db.proxyGroupsDao.order(1, proxyGroup: original, order: 'a2');
      expect((await groups(1)).last, draft.copyWith(order: 'a2'));
      expect(
        await db.proxyGroupsDao.order(2, proxyGroup: original, order: 'a3'),
        0,
      );
    },
  );

  for (final table in ['rules', 'parent', 'icon', 'group']) {
    test(
      'failure at $table restores all references, group and icon history',
      () async {
        final target = switch (table) {
          'rules' => 'UPDATE ON rules',
          'parent' => 'UPDATE ON proxy_groups WHEN OLD.id = 12',
          'icon' => 'INSERT ON icon_records',
          _ => 'UPDATE ON proxy_groups WHEN OLD.id = 11',
        };
        await db.customStatement('''
        CREATE TRIGGER fail_save BEFORE $target
        BEGIN SELECT RAISE(ABORT, 'fixture failure'); END
      ''');
        final before = await custom(1);
        final links = await db.rulesDao.queryAllLinks();
        await expectLater(rename(), throwsA(anything));
        expect(await groups(1), [original, parent]);
        expect(await groups(2), foreign);
        expect(await custom(1), before);
        expect(await db.rulesDao.queryAllLinks(), links);
        expect(await db.rulesDao.queryAllRules(), hasLength(3));
        expect(await db.iconRecordsDao.get(icon), isNull);
        await db.customStatement('DROP TRIGGER fail_save');
        expect(await rename(), {31, 32});
      },
    );
  }

  test('reject duplicate, stale, missing and foreign group writes', () async {
    expect(
      await db.proxyGroupsDao.saveGroup(
        1,
        draft.copyWith(name: 'parent'),
        original: original,
      ),
      isNull,
    );
    await expectLater(
      db.proxyGroupsDao.saveGroup(
        1,
        draft.copyWith(profileId: 2),
        original: original,
      ),
      throwsStateError,
    );
    await expectLater(
      db.proxyGroupsDao.saveGroup(1, draft.copyWith(id: 21), original: null),
      throwsA(anything),
    );
    await expectLater(
      db.proxyGroupsDao.saveGroup(
        3,
        draft.copyWith(profileId: 3),
        original: null,
      ),
      throwsStateError,
    );
    expect(await groups(2), foreign);
    expect(await db.iconRecordsDao.get(icon), isNull);
    expect(await rename(), {31, 32});
    await expectLater(rename(), throwsStateError);
    expect((await groups(1)).first, draft);
  });

  test('new group uses its own profile and persists its position', () async {
    const added = ProxyGroup(id: 13, name: 'new', type: GroupType.Selector);
    expect(
      await db.proxyGroupsDao.saveGroup(1, added, original: null),
      isEmpty,
    );
    final actual = (await groups(1)).first;
    expect(actual.profileId, 1);
    expect(actual.name, 'new');
    expect(actual.order, isNotNull);
    expect(await groups(2), foreign);
  });

  test('delete rechecks the committed identity, references and owner', () async {
    await expectLater(
      db.proxyGroupsDao.deleteGroup(1, parent.copyWith(name: 'draft')),
      throwsStateError,
    );
    await expectLater(
      db.proxyGroupsDao.deleteGroup(2, parent),
      throwsStateError,
    );
    expect(await db.proxyGroupsDao.deleteGroup(1, original), isFalse);
    expect(await groups(1), [original, parent]);
    expect(await db.proxyGroupsDao.deleteGroup(1, parent), isTrue);
    // Removing only the parent is insufficient. Two custom rules still point here.
    expect(await db.proxyGroupsDao.deleteGroup(1, original), isFalse);
    await db.customStatement(
      'DELETE FROM profile_rule_mapping WHERE profile_id = 1 AND scene = ?',
      [RuleScene.custom.name],
    );
    expect(await db.proxyGroupsDao.deleteGroup(1, original), isTrue);
    expect(await groups(1), isEmpty);
    expect(await groups(2), foreign);
    expect((await custom(2)).single.ruleTarget, oldName);
    expect(
      (await db.rulesDao.queryProfileAddedRules(1).get()).single.ruleTarget,
      oldName,
    );
    await expectLater(
      db.proxyGroupsDao.deleteGroup(1, original),
      throwsStateError,
    );
  });

  test('group-only reference and failed deletes never remove data', () async {
    await db.customStatement(
      'DELETE FROM profile_rule_mapping WHERE profile_id = 1',
    );
    expect(await db.proxyGroupsDao.deleteGroup(1, original), isFalse);
    await db.customStatement("""
      CREATE TRIGGER fail_delete BEFORE DELETE ON proxy_groups
      BEGIN SELECT RAISE(ABORT, 'fixture failure'); END
    """);
    await expectLater(
      db.proxyGroupsDao.deleteGroup(1, parent),
      throwsA(anything),
    );
    expect(await groups(1), [original, parent]);
    expect(await groups(2), foreign);
  });
}
