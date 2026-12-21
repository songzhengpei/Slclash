import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';

enum GroupIssue { empty, duplicate, missingMember, missingProvider, cycle }

/// Check the graph as it will look after the DAO rewrites old group names.
/// Walk from the edited group only so an unrelated broken group can be repaired
/// separately. An explicit stack also handles very deep imported groups.
GroupIssue? checkGroupDraft(ProxyGroup draft, CustomOverwriteDate data) {
  if (draft.name.trim().isEmpty) return GroupIssue.empty;
  final groups = <String, ProxyGroup>{};
  String? original;
  for (final group in data.proxyGroups) {
    if (group.id == draft.id) {
      original = group.name;
    } else {
      groups[group.name] = group;
    }
  }
  final leaves = {
    ...RuleTarget.baseTargets,
    ...data.proxies.map((proxy) => proxy.name),
  };
  if (groups.containsKey(draft.name) || leaves.contains(draft.name)) {
    return GroupIssue.duplicate;
  }
  if (!data.proxyProviders.containsAll(draft.use ?? const [])) {
    return GroupIssue.missingProvider;
  }
  final pending = [...?draft.proxies];
  final visited = <String>{};
  while (pending.isNotEmpty) {
    final name = pending.removeLast();
    if (name == original || name == draft.name) return GroupIssue.cycle;
    if (!visited.add(name) || leaves.contains(name)) continue;
    final group = groups[name];
    if (group == null) return GroupIssue.missingMember;
    pending.addAll(group.proxies ?? const []);
  }
  return null;
}

bool groupInUse(ProxyGroup group, List<ProxyGroup> groups, List<Rule> rules) =>
    groups.any(
      (other) =>
          other.id != group.id && other.proxies?.contains(group.name) == true,
    ) ||
    rules.any(
      (rule) =>
          rule.ruleAction != RuleAction.SUB_RULE &&
          rule.realTarget == group.name,
    );

enum RuleIssue { content, target, provider }

RuleIssue? checkRuleDraft(
  Rule rule,
  CustomOverwriteDate data,
  List<String> ruleProviders,
) {
  if (rule.ruleAction != RuleAction.MATCH &&
      rule.realContent?.trim().isNotEmpty != true) {
    return RuleIssue.content;
  }
  if (rule.ruleAction == RuleAction.RULE_SET &&
      !ruleProviders.contains(rule.ruleProvider)) {
    return RuleIssue.provider;
  }
  final targets = rule.ruleAction == RuleAction.SUB_RULE
      ? data.subRules
      : data.ruleTargets;
  if (!targets.contains(rule.realTarget)) return RuleIssue.target;
  return null;
}
