part of 'runtime_field_spec.dart';

const logicalRules = {'AND', 'OR', 'NOT', 'SUB-RULE'};
const parameterRules = {
  'IP-CIDR',
  'IP-CIDR6',
  'IP-SUFFIX',
  'IP-ASN',
  'GEOIP',
  'RULE-SET',
};
const runtimeInboundTypes = [
  'HTTP',
  'HTTPS',
  'SOCKS',
  'SOCKS4',
  'SOCKS5',
  'SHADOWSOCKS',
  'SNELL',
  'VMESS',
  'VLESS',
  'REDIR',
  'TPROXY',
  'TROJAN',
  'TUNNEL',
  'TUN',
  'TUIC',
  'HYSTERIA2',
  'ANYTLS',
  'MIERU',
  'SUDOKU',
  'TRUSTTUNNEL',
  'SHADOWQUIC',
  'INNER',
];

/// Child expressions have no target. Keep the original slices so editing a
/// sibling never reconstructs regexes, spaces or extension parameters.
List<String>? runtimeConditions(String type, String payload) {
  if (!logicalRules.contains(type)) return null;
  final single = type == 'SUB-RULE';
  if (!single && (!payload.startsWith('(') || !payload.endsWith(')'))) {
    return null;
  }
  final body = single ? payload : payload.substring(1, payload.length - 1);
  final children = <String>[];
  var level = 0, start = 0;
  for (var i = 0; i < body.length; i++) {
    final char = body[i];
    if (char == '(') {
      if (level++ == 0) {
        final separator = body.substring(start, i).trim();
        if (separator != (children.isEmpty ? '' : ',')) return null;
        start = i + 1;
      }
    } else if (char == ')') {
      if (--level < 0) return null;
      if (level == 0) {
        children.add(body.substring(start, i));
        start = i + 1;
      }
    }
  }
  if (level != 0 ||
      body.substring(start).trim().isNotEmpty ||
      children.isEmpty ||
      (single || type == 'NOT') && children.length != 1) {
    return null;
  }
  return children;
}

String joinRuntimeConditions(String type, List<String> children) {
  final body = children.map((v) => '($v)').join(',');
  return type == 'SUB-RULE' ? body : '($body)';
}

enum RuntimeRuleError {
  unsupported,
  match,
  target,
  reference,
  cycle,
  parameters,
}

/// Shared by the text and tree controls. Unsupported extensions are kept
/// verbatim. Go remains authoritative for regexes, GeoData and rule providers.
RuntimeRuleError? runtimeRuleError(
  RuntimeFieldSpec spec,
  RuntimeRule rule, {
  int depth = 0,
}) {
  final (:type, :match, :target, :flags) = rule;
  final nested = depth > 0;
  final hasTarget = !nested && !spec.classical;
  if (depth > 64 ||
      !(nested ? runtimeRuleTypes : spec.ruleTypes).contains(type) ||
      nested && (type == 'MATCH' || type == 'SUB-RULE')) {
    return RuntimeRuleError.unsupported;
  }
  if (type != 'MATCH' && match.isEmpty ||
      type == 'MATCH' && match.isNotEmpty ||
      !compositeRules.contains(type) && match.contains(',')) {
    return RuntimeRuleError.match;
  }
  if (hasTarget && (target.isEmpty || target.contains(',')) ||
      !hasTarget && target.isNotEmpty) {
    return RuntimeRuleError.target;
  }
  if (flags.isNotEmpty &&
      (!parameterRules.contains(type) ||
          flags
              .split(',')
              .any((v) => !{'src', 'no-resolve'}.contains(v.trim())))) {
    return RuntimeRuleError.parameters;
  }
  if (hasTarget) {
    if (spec.fakeIpRule) {
      if (!{'fake-ip', 'real-ip'}.contains(target.toLowerCase())) {
        return RuntimeRuleError.target;
      }
    } else if (type == 'SUB-RULE') {
      if (!spec.names('sub-rules').contains(target)) {
        return RuntimeRuleError.reference;
      }
      if (spec.path.first == 'sub-rules' &&
          _subRuleCycle(spec.root, spec.path[1], target)) {
        return RuntimeRuleError.cycle;
      }
    } else if (!spec.targets.contains(target)) {
      return RuntimeRuleError.reference;
    }
  }
  if (logicalRules.contains(type)) {
    final children = runtimeConditions(type, match);
    if (children == null) return RuntimeRuleError.unsupported;
    for (final raw in children) {
      final error = runtimeRuleError(
        spec,
        splitRuntimeRule(raw, classical: true),
        depth: depth + 1,
      );
      if (error != null) return error;
    }
    return null;
  }
  if (type == 'RULE-SET' && !spec.names('rule-providers').contains(match)) {
    return RuntimeRuleError.reference;
  }
  final valid = switch (type) {
    'IN-TYPE' =>
      match
          .split('/')
          .every((v) => runtimeInboundTypes.contains(v.trim().toUpperCase())),
    'NETWORK' => const {'TCP', 'UDP'}.contains(match.toUpperCase()),
    'DST-PORT' ||
    'SRC-PORT' ||
    'IN-PORT' => match == '*' || validRuntimeRanges(match, min: 0),
    'DSCP' => validRuntimeRanges(match, min: 0, max: 63),
    'UID' => validRuntimeRanges(match, min: 0, max: 0xffffffff),
    'IP-CIDR' ||
    'IP-CIDR6' ||
    'SRC-IP-CIDR' ||
    'IP-SUFFIX' ||
    'SRC-IP-SUFFIX' => validRuntimeCidr(match),
    _ => true,
  };
  return valid ? null : RuntimeRuleError.match;
}

bool _subRuleCycle(Document root, String source, String next) {
  final seen = <String>{};
  final pending = [next];
  while (pending.isNotEmpty) {
    final name = pending.removeLast();
    if (name == source) return true;
    if (!seen.add(name)) continue;
    final lines = valueAt(root, ['sub-rules', name]);
    if (lines is! List) continue;
    for (final line in lines.whereType<String>()) {
      final rule = splitRuntimeRule(line);
      if (rule.type == 'SUB-RULE') pending.add(rule.target);
    }
  }
  return false;
}
