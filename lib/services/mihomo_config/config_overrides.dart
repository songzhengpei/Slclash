import 'dart:io';

import 'package:collection/collection.dart';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

const globalAllowedKeys = {
  'dns.enable',
  'dns.enhanced-mode',
  'dns.ipv6',
  'dns.nameserver',
  'dns.fallback',
  'dns.default-nameserver',
  'dns.respect-rules',
  'dns.use-hosts',
  'dns.prefer-h3',
  'dns.use-system-hosts',
  'dns.fake-ip-range',
  'dns.fake-ip-filter',
  'dns.proxy-server-nameserver',
  'dns.nameserver-policy',
  'dns.fallback-filter.geoip',
  'dns.fallback-filter.geoip-code',
  'dns.fallback-filter.geosite',
  'dns.fallback-filter.ipcidr',
  'dns.fallback-filter.domain',
  'hosts',
  'ipv6',
  'sniffer.enable',
  'sniffer.override-destination',
  'sniffer.force-dns-mapping',
  'sniffer.parse-pure-ip',
  'sniffer.force-domain',
  'sniffer.skip-domain',
  'sniffer.skip-src-address',
  'sniffer.skip-dst-address',
  'sniffer.sniff',
  'mixed-port',
  'port',
  'socks-port',
  'allow-lan',
  'external-controller',
  'mode',
  'unified-delay',
  'tcp-concurrent',
  'find-process-mode',
  'log-level',
  'keep-alive-interval',
  'geodata-loader',
  'global-ua',
};

String profileScopeKey(int profileId, String owner) {
  if (owner.isEmpty) throw ArgumentError('Missing profile owner');
  return '$profileId:$owner';
}

dynamic _freeze(dynamic value) {
  if (value is List) return List.unmodifiable(value.map(_freeze));
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key as String: _freeze(entry.value),
    });
  }
  if (value == null || value is bool || value is num || value is String) {
    return value;
  }
  throw const FormatException('Invalid override value');
}

final _credential = RegExp(
  r'@|[?&#](?:token|password|secret|key)=',
  caseSensitive: false,
);

bool _safeText(dynamic value) => value is String && isSafeSharedDnsText(value);

bool isSafeSharedDnsText(String value) {
  if (_credential.hasMatch(value)) return false;
  if (!value.contains('%')) return true;
  try {
    return !_credential.hasMatch(Uri.decodeComponent(value));
  } on ArgumentError {
    return false;
  } on FormatException {
    return false;
  }
}

bool _safeList(dynamic value) => value is List && value.every(_safeText);

// Keep Mihomo patterns such as +.example.org, geosite:cn and rule-set:local.
final _invalidDomain = RegExp(r'[\s\x00-\x1f\x7f%/?#&=]');

bool isSniffDomain(String value) =>
    value.isNotEmpty &&
    !_invalidDomain.hasMatch(value) &&
    isSafeSharedDnsText(value);

final _cidrPattern = RegExp(r'^([0-9a-fA-F:.]+)/([0-9]{1,3})$');

bool _sniffCidr(dynamic value) {
  if (value is! String) return false;
  final match = _cidrPattern.firstMatch(value);
  if (match == null) return false;
  final address = InternetAddress.tryParse(match[1]!);
  return address != null &&
      int.parse(match[2]!) <= address.rawAddress.length * 8;
}

final _portPattern = RegExp(r'^([0-9]{1,5})(?:-([0-9]{1,5}))?$');

bool isSniffPort(String value) {
  final match = _portPattern.firstMatch(value);
  if (match == null) return false;
  final start = int.parse(match[1]!);
  final end = match[2] == null ? start : int.parse(match[2]!);
  return 1 <= start && start <= end && end <= 65535;
}

bool _sniffProtocols(dynamic value) {
  if (value is! Map) return false;
  for (final entry in value.entries) {
    if (!const {'HTTP', 'TLS', 'QUIC'}.contains(entry.key)) return false;
    final spec = entry.value;
    if (spec is! Map ||
        !spec.keys.every(const {'ports', 'override-destination'}.contains) ||
        (spec.containsKey('override-destination') &&
            spec['override-destination'] is! bool)) {
      return false;
    }
    final ports = spec['ports'];
    if (ports is! List || ports.isEmpty) return false;
    for (final port in ports) {
      if (port is! String && port is! int) return false;
      if (!isSniffPort(port.toString())) return false;
    }
  }
  return true;
}

bool isFakeIpRange(String value) {
  final parts = value.split('/');
  return parts.length == 2 &&
      InternetAddress.tryParse(parts.first)?.type == InternetAddressType.IPv4 &&
      RegExp(r'^(?:[0-9]|[12][0-9]|3[0-2])$').hasMatch(parts.last);
}

bool isProxyPort(int value) => value == 0 || (value >= 1024 && value <= 65535);

bool isControllerAddress(String value) {
  final match = RegExp(r'^127\.0\.0\.1:(\d{1,5})$').firstMatch(value);
  if (match == null) return false;
  final port = int.parse(match[1]!);
  return port >= 1 && port <= 65535;
}

final _unsafeUa = RegExp(
  r'[\x00-\x1f\x7f\u0085\u2028\u2029@]|\b(?:bearer|basic)\s+|'
  r'(?:token|password|passwd|secret|key|authorization|cookie)\s*[:=]|'
  r'(?:^|\s)[^:\s]+:(?!//)\S+',
  caseSensitive: false,
);

bool isSafeGlobalUa(String value) {
  if (value.trim().isEmpty || _unsafeUa.hasMatch(value)) return false;
  try {
    return !value.contains('%') ||
        !_unsafeUa.hasMatch(Uri.decodeComponent(value));
  } on FormatException {
    return false;
  } on ArgumentError {
    return false;
  }
}

// Structured edits share the same validation in both scopes. Profile-only
// keys still cannot pass the separate global allowlist.
bool? _validStructuredField(String key, dynamic value) => switch (key) {
  'mixed-port' || 'port' || 'socks-port' => value is int && isProxyPort(value),
  'external-controller' =>
    value is String && (value.isEmpty || isControllerAddress(value)),
  'keep-alive-interval' => value is int && value >= 0 && value <= 3600,
  'find-process-mode' => const {'strict', 'always', 'off'}.contains(value),
  'log-level' => const {
    'silent',
    'error',
    'warning',
    'info',
    'debug',
  }.contains(value),
  'geodata-loader' => const {'memconservative', 'standard'}.contains(value),
  'global-ua' => value is String && isSafeGlobalUa(value),
  'mode' => const {'rule', 'global', 'direct'}.contains(value),
  'rules' => value is List && value.every((item) => item is String && item.trim().isNotEmpty),
  'authentication' => value is List && value.every((item) => item is String),
  'allow-lan' || 'unified-delay' || 'tcp-concurrent' => value is bool,
  _ => null,
};

bool _allowed(String key, dynamic value) {
  if (!globalAllowedKeys.contains(key)) return false;
  final valid = _validStructuredField(key, value);
  if (valid != null) return valid;
  return switch (key) {
    'sniffer.force-domain' || 'sniffer.skip-domain' =>
      value is List && value.every((s) => s is String && isSniffDomain(s)),
    'sniffer.skip-src-address' ||
    'sniffer.skip-dst-address' => value is List && value.every(_sniffCidr),
    'sniffer.sniff' => _sniffProtocols(value),
    'dns.fake-ip-range' => value is String && isFakeIpRange(value),
    'dns.fallback-filter.geoip-code' =>
      value is String && RegExp(r'^[A-Za-z]{2}$').hasMatch(value),
    'dns.nameserver' ||
    'dns.fallback' ||
    'dns.default-nameserver' ||
    'dns.proxy-server-nameserver' ||
    'dns.fake-ip-filter' ||
    'dns.fallback-filter.geosite' ||
    'dns.fallback-filter.ipcidr' ||
    'dns.fallback-filter.domain' => _safeList(value),
    'hosts' || 'dns.nameserver-policy' =>
      value is Map &&
          value.entries.every(
            (entry) =>
                _safeText(entry.key) &&
                (_safeText(entry.value) || _safeList(entry.value)),
          ),
    'dns.enhanced-mode' => _safeText(value),
    _ => value is bool,
  };
}

class ProfileOverrideEntry {
  ProfileOverrideEntry({Map<String, dynamic> fields = const {}, this.yamlPatch})
    : fields = _freeze(fields);
  final Map<String, dynamic> fields;
  final String? yamlPatch;

  // Older advanced drafts can set routing keys too. Never edit the subscription.
  late final Map<String, dynamic> routingPatch = _routingPatch();
  Map<String, dynamic> _routingPatch() {
    if (yamlPatch == null) return const {};
    try {
      final root = loadYaml(yamlPatch!);
      if (root is Map) {
        return Map.unmodifiable({
          for (final key in ['mode', 'rules'])
            if (root.containsKey(key)) key: root[key],
        });
      }
    } on YamlException {
      // A malformed imported draft will be reported by the pipeline.
    }
    return const {};
  }

  factory ProfileOverrideEntry.fromJson(Map<String, dynamic> json) =>
      ProfileOverrideEntry(
        fields: {
          for (final e in (json['fields'] as Map? ?? const {}).entries)
            if (!(e.key == 'mode' || e.key == 'rules') || _validStructuredField(e.key, e.value) == true)
              e.key as String: e.value,
        },
        yamlPatch: json['yamlPatch'],
      );
  Map<String, dynamic> toJson() => {
    'fields': fields,
    if (yamlPatch != null) 'yamlPatch': yamlPatch,
  };
}

class ConfigOverrides {
  const ConfigOverrides.empty() : global = const {}, profiles = const {};

  ConfigOverrides({
    Map<String, dynamic> global = const {},
    Map<String, ProfileOverrideEntry> profiles = const {},
  }) : global = Map.unmodifiable({
         for (final entry in global.entries)
           if (_allowed(entry.key, entry.value))
             entry.key: _freeze(entry.value),
       }),
       profiles = Map.unmodifiable({
         for (final entry in profiles.entries)
           if (entry.value.fields.isNotEmpty || entry.value.yamlPatch != null)
             entry.key: entry.value,
       });

  final Map<String, dynamic> global;
  final Map<String, ProfileOverrideEntry> profiles;

  factory ConfigOverrides.fromJson(Map<String, dynamic> json) =>
      ConfigOverrides(
        global: json['global'] ?? const {},
        profiles: {
          for (final entry in (json['profiles'] as Map? ?? const {}).entries)
            entry.key as String: ProfileOverrideEntry.fromJson(entry.value),
        },
      );

  Map<String, dynamic> toJson() => {
    'global': global,
    'profiles': profiles.map((k, v) => MapEntry(k, v.toJson())),
  };

  ConfigOverrides _replace(String scope, ProfileOverrideEntry entry) =>
      ConfigOverrides(global: global, profiles: {...profiles, scope: entry});

  ConfigOverrides setField(String key, dynamic value, {String? scope}) {
    if (scope == null) {
      if (!_allowed(key, value)) return this;
      return ConfigOverrides(
        global: {...global, key: value},
        profiles: profiles,
      );
    }
    if (_validStructuredField(key, value) == false) return this;
    final old = profiles[scope];
    return _replace(
      scope,
      ProfileOverrideEntry(
        fields: {...?old?.fields, key: value},
        yamlPatch: old?.yamlPatch,
      ),
    );
  }

  // Remove only a conflicting top-level routing key, keeping comments and
  // unrelated user edits. Fail closed if an alias prevents a safe removal.
  ConfigOverrides withoutRoutingPatch(String scope, String key) {
    final entry = profiles[scope];
    if (entry == null || !entry.routingPatch.containsKey(key)) return this;
    final editor = YamlEditor(entry.yamlPatch!);
    editor.remove([key]);
    final remaining = editor.toString();
    final parsed = loadYaml(remaining);
    return setYamlPatch(scope, parsed == null || (parsed is Map && parsed.isEmpty) ? null : remaining);
  }

  ConfigOverrides clearField(String key, {String? scope}) {
    if (scope == null) {
      return ConfigOverrides(
        global: {...global}..remove(key),
        profiles: profiles,
      );
    }
    final old = profiles[scope];
    return _replace(
      scope,
      ProfileOverrideEntry(
        fields: {...?old?.fields}..remove(key),
        yamlPatch: old?.yamlPatch,
      ),
    );
  }

  ConfigOverrides clearScope([String? scope]) => scope == null
      ? ConfigOverrides(profiles: profiles)
      : ConfigOverrides(global: global, profiles: {...profiles}..remove(scope));

  ConfigOverrides setYamlPatch(String scope, String? yamlPatch) => _replace(
    scope,
    ProfileOverrideEntry(
      fields: profiles[scope]?.fields ?? const {},
      yamlPatch: yamlPatch?.trim().isEmpty == true ? null : yamlPatch,
    ),
  );

  static const _equality = DeepCollectionEquality();
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfigOverrides && _equality.equals(toJson(), other.toJson());
  @override
  int get hashCode => _equality.hash(toJson());
}
