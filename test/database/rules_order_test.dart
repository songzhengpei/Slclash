import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database db;

  setUp(() {
    db = Database(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  test('queryAddedRules prioritizes profile rules and keeps UI order ASC', () async {
    const profileId = 10;
    await db.profiles.put(
      const Profile(
        id: profileId,
        label: 'Test',
        url: 'https://example.com/sub',
        autoUpdateDuration: Duration(hours: 1),
      ).toCompanion(),
    );

    const g1 = Rule(
      id: 1,
      ruleAction: RuleAction.DOMAIN,
      content: 'global-top.example',
      ruleTarget: 'DIRECT',
      order: 'a0',
    );
    const g2 = Rule(
      id: 2,
      ruleAction: RuleAction.DOMAIN,
      content: 'global-bottom.example',
      ruleTarget: 'REJECT',
      order: 'a1',
    );
    const gDisabled = Rule(
      id: 3,
      ruleAction: RuleAction.DOMAIN,
      content: 'global-disabled.example',
      ruleTarget: 'DIRECT',
      order: 'a00',
    );
    const p1 = Rule(
      id: 4,
      ruleAction: RuleAction.DOMAIN,
      content: 'profile-top.example',
      ruleTarget: 'DIRECT',
      order: 'a0',
    );
    const p2 = Rule(
      id: 5,
      ruleAction: RuleAction.DOMAIN,
      content: 'profile-bottom.example',
      ruleTarget: 'REJECT',
      order: 'a1',
    );

    await db.rulesDao.putGlobalRule(g2);
    await db.rulesDao.putGlobalRule(g1);
    await db.rulesDao.putGlobalRule(gDisabled);
    await db.rulesDao.putDisabledLink(profileId, gDisabled.id);
    await db.rulesDao.putProfileAddedRule(profileId, p2);
    await db.rulesDao.putProfileAddedRule(profileId, p1);

    final ordered = await db.rulesDao.queryAddedRules(profileId).get();
    expect(ordered.map((r) => r.content).toList(), [
      'profile-top.example',
      'profile-bottom.example',
      'global-top.example',
      'global-bottom.example',
    ]);
  });

  test(
    'delRules removes both rules rows and profile_rule_mapping links',
    () async {
      const profileId = 10;
      await db.profiles.put(
        const Profile(
          id: profileId,
          label: 'Test',
          url: 'https://example.com/sub',
          autoUpdateDuration: Duration(hours: 1),
        ).toCompanion(),
      );

      const globalRule = Rule(
        id: 101,
        ruleAction: RuleAction.DOMAIN,
        content: 'delete-global.example',
        ruleTarget: 'DIRECT',
        order: 'a0',
      );
      const profileRule = Rule(
        id: 102,
        ruleAction: RuleAction.DOMAIN,
        content: 'delete-profile.example',
        ruleTarget: 'REJECT',
        order: 'a1',
      );
      const keptRule = Rule(
        id: 103,
        ruleAction: RuleAction.DOMAIN,
        content: 'keep.example',
        ruleTarget: 'DIRECT',
        order: 'a2',
      );

      await db.rulesDao.putGlobalRule(globalRule);
      await db.rulesDao.putDisabledLink(profileId, globalRule.id);
      await db.rulesDao.putProfileAddedRule(profileId, profileRule);
      await db.rulesDao.putProfileAddedRule(profileId, keptRule);

      await db.rulesDao.delRules([globalRule.id, profileRule.id]);

      final remainingRules = await db.rulesDao.queryAllRules();
      final remainingLinks = await db.rulesDao.queryAllLinks();

      expect(remainingRules.map((r) => r.id).toList(), [keptRule.id]);
      expect(remainingLinks.map((l) => l.ruleId).toList(), [keptRule.id]);
    },
  );
}
