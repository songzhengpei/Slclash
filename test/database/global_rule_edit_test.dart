import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database db;
  const original = Rule(
    id: 10,
    content: 'shared.invalid',
    ruleTarget: 'DIRECT',
    order: 'a0',
  );
  final other = original.copyWith(
    id: 11,
    content: 'second.invalid',
    order: 'a1',
  );
  final edit = original.copyWith(ruleTarget: 'REJECT', order: null);
  final initial = [original, other];
  Future<List<Rule>> globals() => db.rulesDao.queryGlobalAddedRules().get();

  Future<void> append(
    int id,
    int? owner,
    RuleScene? scene,
    String order,
  ) async {
    await db.profileRuleLinks.put(
      ProfileRuleLink(
        profileId: owner,
        ruleId: id,
        scene: scene,
        order: order,
      ).toCompanion(),
    );
  }

  Future<void> checkScoped() async {
    expect(await db.rulesDao.queryProfileCustomRules(1).get(), [
      original.copyWith(order: 'b00'),
    ]);
    expect(await db.rulesDao.queryProfileAddedRules(2).get(), [
      original.copyWith(order: 'c000'),
    ]);
    expect(await db.rulesDao.queryProfileAddedRules(3).get(), [
      original.copyWith(order: 'd0000'),
    ]);
    // Profile 3 has both an added and a disabled reference to this ID.
    expect(
      (await db.rulesDao.queryAddedRules(3).get()).map((r) => r.id),
      isNot(contains(original.id)),
    );
  }

  Future<Rule> saveEdit() =>
      db.rulesDao.putGlobalRule(edit, previous: original, snapshot: initial);

  setUp(() async {
    db = Database(NativeDatabase.memory());
    await db.customStatement('PRAGMA foreign_keys = ON');
    for (final owner in [1, 2, 3]) {
      await db.profiles.put(
        Profile(
          id: owner,
          autoUpdateDuration: const Duration(days: 1),
        ).toCompanion(),
      );
    }
    for (final rule in initial) {
      await db.rules.put(rule.toCompanion());
      await append(rule.id, null, null, rule.order!);
    }
    await append(10, 1, RuleScene.custom, 'b00');
    await append(10, 1, RuleScene.disabled, 'b01');
    await append(10, 2, RuleScene.added, 'c000');
    await append(10, 3, RuleScene.added, 'd0000');
    await append(10, 3, RuleScene.disabled, 'd0001');
    await append(11, 1, RuleScene.disabled, 'b02');
  });
  tearDown(() => db.close());

  test(
    'editing shared global rules moves only their own disabled mappings',
    () async {
      final saved = await saveEdit();
      expect(saved.id, isNot(original.id));
      expect(saved, edit.copyWith(id: saved.id, order: original.order));
      expect(await globals(), [saved, other]);
      await checkScoped();
      expect(await db.rulesDao.queryProfileDisabledRules(1).get(), [
        saved.copyWith(order: 'b01'),
        other.copyWith(order: 'b02'),
      ]);
      expect(await db.rulesDao.queryAddedRules(1).get(), isEmpty);
      expect(
        await db.rulesDao.queryAddedRules(2).get(),
        containsAll([saved, original.copyWith(order: 'c000')]),
      );
      expect(await db.rulesDao.queryAddedRules(3).get(), [other]);
      final current = await globals();
      final changed = await db.rulesDao.putGlobalRule(
        other.copyWith(content: 'changed.invalid', order: null),
        previous: other,
        snapshot: current,
      );
      expect(changed.id, other.id);
      expect(changed.order, other.order);
      expect(await db.rulesDao.queryAddedRules(1).get(), isEmpty);
      await db.rulesDao.deleteGlobalRules({
        saved.id,
      }, snapshot: await globals());
      expect(await db.rulesDao.queryProfileDisabledRules(1).get(), [
        changed.copyWith(order: 'b02'),
      ]);
      await checkScoped();
    },
  );

  test(
    'delete unlinks global and its exclusions, collecting only orphan rows',
    () async {
      await db.rulesDao.deleteGlobalRules({10, 11}, snapshot: initial);
      expect(await globals(), isEmpty);
      await checkScoped();
      expect(await db.rulesDao.queryProfileDisabledRules(1).get(), isEmpty);
      expect(await db.rulesDao.queryAllRules(), [
        original.copyWith(order: null),
      ]);
      expect(await db.rulesDao.queryAddedRules(2).get(), [
        original.copyWith(order: 'c000'),
      ]);
      expect(await db.rulesDao.queryAddedRules(3).get(), isEmpty);
    },
  );

  test(
    'stale edits, deletes, inserts and reorders fail without partial writes',
    () async {
      await db.rulesDao.orderGlobalRule(
        snapshot: initial,
        ruleId: 11,
        order: 'Zz',
      );
      final reordered = [other.copyWith(order: 'Zz'), original];
      expect(await globals(), reordered);
      await expectLater(saveEdit(), throwsStateError);
      await expectLater(
        db.rulesDao.deleteGlobalRules({10, 11}, snapshot: initial),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.orderGlobalRule(snapshot: initial, ruleId: 10, order: 'a2'),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.putGlobalRule(
          const Rule(),
          previous: null,
          snapshot: initial,
        ),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.deleteGlobalRules({10, 999}, snapshot: reordered),
        throwsStateError,
      );
      await expectLater(
        db.rulesDao.putGlobalRule(edit, previous: other, snapshot: reordered),
        throwsStateError,
      );
      expect(await globals(), reordered);
      await checkScoped();
    },
  );

  test(
    'new dialog rows get unique IDs and an explicit collision cannot overwrite a scoped rule',
    () async {
      await db.rulesDao.deleteGlobalRules({10}, snapshot: initial);
      await expectLater(
        db.rulesDao.putGlobalRule(edit, previous: null, snapshot: [other]),
        throwsA(anything),
      );
      await checkScoped();
      final first = await db.rulesDao.putGlobalRule(
        edit.copyWith(id: -1),
        previous: null,
        snapshot: [other],
      );
      final second = await db.rulesDao.putGlobalRule(
        edit.copyWith(id: -1),
        previous: null,
        snapshot: await globals(),
      );
      expect({first.id, second.id, -1}, hasLength(3));
      expect(await globals(), [second, first, other]);
    },
  );

  test('failed split or orphan deletion rolls back all mappings', () async {
    final before = await db.rulesDao.queryAllLinks();
    await db.customStatement(
      "CREATE TRIGGER fail_split BEFORE INSERT ON profile_rule_mapping WHEN NEW.scene = 'disabled' BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await expectLater(saveEdit(), throwsA(anything));
    expect(await globals(), initial);
    expect(await db.rulesDao.queryAllLinks(), unorderedEquals(before));
    expect(await db.rulesDao.queryAllRules(), hasLength(2));
    await db.customStatement(
      "CREATE TRIGGER fail_cleanup BEFORE DELETE ON rules BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await expectLater(
      db.rulesDao.deleteGlobalRules({10, 11}, snapshot: initial),
      throwsA(anything),
    );
    expect(await db.rulesDao.queryAllLinks(), unorderedEquals(before));
    expect(await globals(), initial);
    await checkScoped();
  });

  test(
    'orphan links do not acquire a new rule and ignored deletes do not claim success',
    () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await append(500, 1, RuleScene.custom, 'a4');
      await db.customStatement('PRAGMA foreign_keys = ON');
      await expectLater(
        db.rulesDao.putGlobalRule(
          edit.copyWith(id: 500),
          previous: null,
          snapshot: initial,
        ),
        throwsStateError,
      );
      await db.customStatement(
        'CREATE TRIGGER ignore_unlink BEFORE DELETE ON profile_rule_mapping WHEN OLD.rule_id = 11 BEGIN SELECT RAISE(IGNORE); END',
      );
      await expectLater(
        db.rulesDao.deleteGlobalRules({10, 11}, snapshot: initial),
        throwsStateError,
      );
      expect(await globals(), initial);
      await checkScoped();
    },
  );

  test(
    'late toggle cannot hide an added rule after global split or owner deletion',
    () async {
      final updated = await saveEdit();
      await expectLater(
        db.rulesDao.setGlobalRuleDisabled(2, original, disabled: true),
        throwsStateError,
      );
      expect(await db.rulesDao.queryProfileDisabledRules(2).get(), isEmpty);
      await db.rulesDao.setGlobalRuleDisabled(2, updated, disabled: true);
      expect(
        (await db.rulesDao.queryProfileDisabledRules(2).get()).single.id,
        updated.id,
      );
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.deleteProfileLifetime(2);
      await expectLater(
        db.rulesDao.setGlobalRuleDisabled(2, updated, disabled: true),
        throwsStateError,
      );
      expect(await db.rulesDao.queryProfileDisabledRules(2).get(), isEmpty);
    },
  );

  test(
    'global toggle preserves visibility of shared added rows in both directions',
    () async {
      await db.rulesDao.setGlobalRuleDisabled(2, original, disabled: true);
      final visible =
          (await db.rulesDao.queryProfileAddedRules(2).get()).single;
      expect(visible.order, 'c000');
      expect(visible.id, isNot(original.id));
      expect(
        (await db.rulesDao.queryAddedRules(2).get()).map((r) => r.id),
        contains(visible.id),
      );
      await db.rulesDao.setGlobalRuleDisabled(3, original, disabled: false);
      final hidden = (await db.rulesDao.queryProfileAddedRules(3).get()).single;
      expect(hidden.order, 'd0000');
      expect(
        (await db.rulesDao.queryAddedRules(3).get()).map((r) => r.id),
        isNot(contains(hidden.id)),
      );
      expect(await globals(), initial);
    },
  );
}
