import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const a = ProxyGroup(id: 1, name: 'A', type: GroupType.Selector);
  const b = ProxyGroup(
    id: 2,
    name: 'B',
    type: GroupType.Selector,
    proxies: ['A'],
  );
  const c = ProxyGroup(
    id: 3,
    name: 'C',
    type: GroupType.Selector,
    proxies: ['B'],
  );
  const data = CustomOverwriteDate(
    proxyGroups: [a, b, c],
    proxies: [Proxy(name: 'leaf', type: 'ss')],
    proxyProviders: {'provider'},
    ruleTargets: {'A', 'B', 'C', 'leaf', 'DIRECT', 'REJECT'},
    subRules: {'sub'},
  );

  test(
    'rename checks other groups, leaves, reserved names and cycles before writing',
    () {
      for (final name in ['B', 'leaf', 'DIRECT']) {
        expect(
          checkGroupDraft(a.copyWith(name: name), data),
          GroupIssue.duplicate,
        );
      }
      for (final name in ['A', 'new', 'C']) {
        expect(
          checkGroupDraft(a.copyWith(name: 'new', proxies: [name]), data),
          GroupIssue.cycle,
        );
      }
      expect(
        checkGroupDraft(
          a.copyWith(name: 'new', proxies: ['leaf'], use: ['provider']),
          data,
        ),
        isNull,
      );
      expect(
        checkGroupDraft(a.copyWith(proxies: ['missing']), data),
        GroupIssue.missingMember,
      );
      expect(
        checkGroupDraft(a.copyWith(use: ['missing']), data),
        GroupIssue.missingProvider,
      );
      expect(data.proxyGroups, [a, b, c]);
    },
  );

  test(
    'deletion checks saved references without confusing sub-rule labels',
    () {
      expect(groupInUse(a, [a, b], []), isTrue);
      expect(groupInUse(a, [a], [const Rule(ruleTarget: 'A')]), isTrue);
      expect(
        groupInUse(
          a,
          [a],
          [const Rule(ruleAction: RuleAction.SUB_RULE, subRule: 'A')],
        ),
        isFalse,
      );
    },
  );

  test(
    'MATCH is payload-free, other actions require their matching source and target',
    () {
      const match = Rule(ruleAction: RuleAction.MATCH, ruleTarget: 'A');
      expect(checkRuleDraft(match, data, []), isNull);
      expect(match.rawValue, 'MATCH,A');
      expect(
        checkRuleDraft(match.copyWith(ruleTarget: 'gone'), data, []),
        RuleIssue.target,
      );
      const rule = Rule(
        ruleAction: RuleAction.RULE_SET,
        ruleProvider: 'feed',
        ruleTarget: 'A',
      );
      expect(checkRuleDraft(rule, data, []), RuleIssue.provider);
      expect(checkRuleDraft(rule, data, ['feed']), isNull);
      expect(
        checkRuleDraft(const Rule(content: ' ', ruleTarget: 'A'), data, []),
        RuleIssue.content,
      );
      const sub = Rule(
        ruleAction: RuleAction.SUB_RULE,
        content: '(NETWORK,TCP)',
        subRule: 'sub',
      );
      expect(checkRuleDraft(sub, data, []), isNull);
      expect(
        checkRuleDraft(sub.copyWith(subRule: 'A'), data, []),
        RuleIssue.target,
      );
    },
  );
}
