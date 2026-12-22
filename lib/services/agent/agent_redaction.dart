import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';

const configSections = [
  'overview',
  'general',
  'dns',
  'sniffer',
  'rules',
  'proxy-groups',
  'rule-providers',
  'proxy-providers',
  'proxies',
  'all',
];

const _mask = '******';
const _credentials = {
  'secret',
  'external-controller',
  'external-controller-tls',
  'password',
  'uuid',
  'private-key',
  'psk',
  'token',
  'auth-str',
  'auth',
  'obfs-password',
  'short-id',
  'public-key',
  'username',
  'authorization',
  'cookie',
  'proxy-authorization',
  'x-api-key',
  'api-key',
  'client-secret',
};

final _queryCredential = RegExp(
  r'token|secret|pass(word|wd)?|auth|credential|key|sign(ature)?|uuid|psk|user(name)?|session|^sid$',
  caseSensitive: false,
);

String _safeUrl(String value) {
  try {
    final uri = Uri.parse(value);
    if (uri.host.isEmpty || !uri.hasScheme) return _mask;
    return uri
        .removeFragment()
        .replace(
          userInfo: '',
          queryParameters: uri.hasQuery
              ? {
                  for (final e in uri.queryParametersAll.entries)
                    e.key: _queryCredential.hasMatch(e.key) ? [_mask] : e.value,
                }
              : null,
        )
        .toString();
  } on FormatException {
    return _mask;
  } on ArgumentError {
    return _mask;
  }
}

dynamic redactConfigValue(String key, dynamic value) {
  if (value == null) return null;
  final lower = key.toLowerCase();
  if (lower == 'authentication') {
    return value is List
        ? [
            for (final item in value)
              item is String ? maskedAccount(item) : _mask,
          ]
        : _mask;
  }
  if (_credentials.contains(lower)) return _mask;
  if (value is List) {
    return [for (final item in value) redactConfigValue(key, item)];
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key: redactConfigValue(entry.key, entry.value),
    };
  }
  if (value is String &&
      (lower == 'url' ||
          (value.contains('://') &&
              (value.contains('@') || value.contains('?'))))) {
    return _safeUrl(value);
  }
  return value;
}

const _overview = {
  'mode',
  'ipv6',
  'mixed-port',
  'port',
  'socks-port',
  'allow-lan',
  'log-level',
  'find-process-mode',
  'external-controller',
};

Map<String, dynamic> projectEffectiveConfig(
  EffectiveConfig config, {
  String section = 'overview',
  String? ruleQuery,
  int ruleLimit = 100,
  bool includeSecrets = false,
}) {
  if (!configSections.contains(section)) throw ArgumentError.value(section);
  final resolved = config.resolved;
  dynamic project(String key, dynamic value) =>
      includeSecrets ? value : redactConfigValue(key, value);

  Map<String, dynamic> field(String path) {
    final parts = path.split('.');
    final field = config.field<dynamic>(parts);
    return {
      'value': project(parts.last, field.value),
      'configuredValue': project(parts.last, field.configuredValue),
      'source': field.source.name,
      'constraint': field.constraint,
    };
  }

  final all = section == 'all';
  final general = section == 'general';
  final overview = section == 'overview';
  final fields = <String>{
    if (all || general || overview) ..._overview,
    if (all || general) ...[
      'authentication',
      'secret',
      'tcp-concurrent',
      'unified-delay',
    ],
    if (all || overview || section == 'dns') ...[
      'dns.enable',
      'dns.ipv6',
      'dns.enhanced-mode',
      'dns.nameserver',
    ],
    if (all || overview || section == 'sniffer') ...[
      'sniffer.enable',
      'sniffer.override-destination',
      'sniffer.parse-pure-ip',
    ],
  };
  final output = <String, dynamic>{
    'section': section,
    'secretsIncluded': includeSecrets,
    'fields': {for (final path in fields) path: field(path)},
    if (overview) ...{
      'isMinimalNoRules': config.isMinimalNoRules,
      'counts': {
        for (final key in [
          'rules',
          'proxies',
          'proxy-groups',
          'proxy-providers',
          'rule-providers',
        ])
          key: resolved[key]?.length ?? 0,
      },
    },
    for (final e in resolved.entries)
      if (e.key != 'rules' &&
          (all ||
              (general && !configSections.contains(e.key)) ||
              (overview && _overview.contains(e.key)) ||
              (!overview && !general && section == e.key)))
        e.key: project(e.key, e.value),
  };
  if (all || section == 'rules') {
    final rules = (resolved['rules'] as List).cast<String>();
    final needle = ruleQuery?.toLowerCase() ?? '';
    final matches = rules
        .where((r) => r.toLowerCase().contains(needle))
        .take(ruleLimit >= rules.length ? rules.length : ruleLimit + 1)
        .toList();
    output.addAll({
      'rules': matches.take(ruleLimit).toList(),
      'totalRules': rules.length,
      'returnedRules': matches.length > ruleLimit ? ruleLimit : matches.length,
      'truncated': matches.length > ruleLimit,
    });
  }
  return output;
}
