import 'dart:io';

import 'package:collection/collection.dart';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

// These selectors distinguish inheriting from explicitly pinning the same value.
const explicitDnsChoices = {
  'dns.fake-ip-disable-mapping',
  'dns.fallback-lazy-query',
};

/// Mihomo keys that remain global across all profiles (Scheme B).
/// All other editable Mihomo fields are scoped to individual profiles.
const globalOverrideWhitelist = {
  'mode',
  'mixed-port',
  'allow-lan',
  'external-controller',
};

const globalAllowedKeys = {
  'dns.enable',
  'dns.enhanced-mode',
  'dns.ipv6',
  ...sharedDnsServerKeys,
  'dns.respect-rules',
  'dns.use-hosts',
  'dns.prefer-h3',
  'dns.use-system-hosts',
  'dns.fake-ip-range',
  ...explicitDnsChoices,
  'dns.fake-ip-filter',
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

const sharedDnsServerKeys = {
  'dns.nameserver',
  'dns.fallback',
  'dns.default-nameserver',
  'dns.proxy-server-nameserver',
  'dns.nameserver-policy',
};

final _serverEndpoint = RegExp(r'^([a-z0-9]+)://([^/]*)(.*)$', caseSensitive: false);
final _unsafeEndpoint = RegExp(r'[\s\x00-\x1f\x7f@?%\\]');
final _fragment = RegExp(r'^(?:h3=(?:true|false)|[\w.\-\u0080-\uffff]+)$');
const _privateDomains = ['dns.nextdns.io', 'dns.controld.com', 'd.adguard-dns.com'];

bool isSafeSharedDnsServer(String value) {
  if (value.isEmpty || _unsafeEndpoint.hasMatch(value)) return false;
  final parts = value.split('#');
  if (parts.length > 2 ||
      (parts.length == 2 && !parts.last.split('&').every(_fragment.hasMatch))) {
    return false;
  }
  final address = parts.first;
  if (address == 'system://' || InternetAddress.tryParse(address) != null) return true;

  final match = _serverEndpoint.firstMatch(address);
  final scheme = match?[1]?.toLowerCase();
  final authority = match?[2] ?? address;
  final path = match?[3] ?? '';
  if (scheme == 'dhcp') {
    return path.isEmpty && RegExp(r'^[\w.-]*$').hasMatch(authority);
  }
  if (scheme != null) {
    if (const {'http', 'https', 'h3'}.contains(scheme)) {
      if (!const {'', '/', '/dns-query'}.contains(path)) return false;
    } else if (!const {'tls', 'quic', 'tcp', 'udp'}.contains(scheme) || path.isNotEmpty) {
      return false;
    }
  }

  final uri = Uri.tryParse('udp://$authority');
  if (uri == null || uri.host.isEmpty || uri.path.isNotEmpty || authority.endsWith(':')) return false;
  if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return false;
  if (InternetAddress.tryParse(uri.host) != null) return true;
  if (scheme == null) return false;
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (host.split('.').any((label) => !RegExp(r'^[a-z0-9-]+$').hasMatch(label))) return false;
  return !_privateDomains.any((suffix) => host.endsWith('.$suffix'));
}

bool _safeServers(dynamic value) =>
    value is List && value.every((item) => item is String && isSafeSharedDnsServer(item));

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
  _ when explicitDnsChoices.contains(key) => value is bool,
  'allow-lan' ||
  'unified-delay' ||
  'tcp-concurrent' => value is bool,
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
    'dns.proxy-server-nameserver' => _safeServers(value),
    'dns.fake-ip-filter' ||
    'dns.fallback-filter.geosite' ||
    'dns.fallback-filter.ipcidr' ||
    'dns.fallback-filter.domain' => _safeList(value),
    'dns.nameserver-policy' =>
      value is Map && value.entries.every((e) =>
          _safeText(e.key) &&
          (e.value is String ? isSafeSharedDnsServer(e.value) : _safeServers(e.value))),
    'hosts' =>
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

  // Parse once per immutable entry. Keep malformed imported drafts for the
  // pipeline to report rather than silently discarding user text.
  late final YamlMap? patchMap = _parsePatch();
  YamlMap? _parsePatch() {
    if (yamlPatch == null) return null;
    try {
      final root = loadYaml(yamlPatch!);
      return root is YamlMap ? root : null;
    } on YamlException {
      return null;
    }
  }

  factory ProfileOverrideEntry.fromJson(Map<String, dynamic> json) =>
      ProfileOverrideEntry(
        fields: {
          for (final e in (json['fields'] as Map? ?? const {}).entries)
            if (!const {'mode', 'rules', ...explicitDnsChoices}.contains(e.key) ||
                _validStructuredField(e.key, e.value) == true)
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

  bool get hasLegacyGlobalKeys =>
      global.keys.any((key) => !globalOverrideWhitelist.contains(key));

  /// Removes non-whitelist legacy keys from [global] without copying them
  /// into any profile scope (used when no profiles exist to receive them).
  ConfigOverrides stripLegacyGlobalKeys() {
    if (!hasLegacyGlobalKeys) return this;
    return ConfigOverrides(
      global: {
        for (final entry in global.entries)
          if (globalOverrideWhitelist.contains(entry.key))
            entry.key: entry.value,
      },
      profiles: profiles,
    );
  }

  /// Moves legacy non-whitelist keys out of [global] into each target scope's
  /// `fields` without overwriting existing profile overrides or `yamlPatch`
  /// paths. Returns `this` unchanged if nothing needs migrating or if no target
  /// scopes are available yet.
  ConfigOverrides migrateLegacyGlobalToScopes(Iterable<String> targetScopes) {
    final legacy = <String, dynamic>{
      for (final entry in global.entries)
        if (!globalOverrideWhitelist.contains(entry.key))
          entry.key: entry.value,
    };
    if (legacy.isEmpty) return this;
    final scopes = targetScopes.where((scope) => scope.isNotEmpty).toSet();
    if (scopes.isEmpty) return this;
    final retainedGlobal = <String, dynamic>{
      for (final entry in global.entries)
        if (globalOverrideWhitelist.contains(entry.key))
          entry.key: entry.value,
    };
    final nextProfiles = <String, ProfileOverrideEntry>{...profiles};
    for (final scope in scopes) {
      final old = nextProfiles[scope];
      final merged = <String, dynamic>{...?old?.fields};
      var changed = false;
      for (final entry in legacy.entries) {
        if (merged.containsKey(entry.key) ||
            hasYamlPatchPath(scope, entry.key.split('.'))) {
          continue;
        }
        merged[entry.key] = entry.value;
        changed = true;
      }
      if (changed) {
        nextProfiles[scope] = ProfileOverrideEntry(
          fields: merged,
          yamlPatch: old?.yamlPatch,
        );
      }
    }
    return ConfigOverrides(global: retainedGlobal, profiles: nextProfiles);
  }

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

  bool hasYamlPatchPath(String scope, List<String> path) {
    dynamic node = profiles[scope]?.patchMap;
    for (final part in path) {
      if (node is! Map || !node.containsKey(part)) return false;
      node = node[part];
    }
    return path.isNotEmpty;
  }

  ConfigOverrides withoutYamlPatchPath(String scope, List<String> path) {
    final entry = profiles[scope];
    if (entry?.yamlPatch == null || path.isEmpty) return this;
    final text = entry!.yamlPatch!;
    final root = entry.patchMap;
    if (root == null) throw const FormatException('Invalid YAML patch');
    if (!hasYamlPatchPath(scope, path)) return this;

    // Check the full path for aliases before pruning any empty ancestors.
    final editor = YamlEditor(text)..remove(path);
    var parent = root;
    var depth = 1;
    for (var i = 1; i < path.length; i++) {
      parent = parent[path[i - 1]] as YamlMap;
      if (parent.length > 1) depth = i + 1;
    }
    if (depth == 1 && root.length == 1) return setYamlPatch(scope, null);
    final result = depth == path.length
        ? editor
        : (YamlEditor(text)..remove(path.take(depth)));
    return setYamlPatch(scope, result.toString());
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

  ConfigOverrides pruneProfileOwners(int profileId, {String? keepScope}) {
    final prefix = '$profileId:';
    final hasStale = profiles.keys.any(
      (key) => key.startsWith(prefix) && key != keepScope,
    );
    if (!hasStale) return this;
    return ConfigOverrides(
      global: global,
      profiles: {
        for (final entry in profiles.entries)
          if (!entry.key.startsWith(prefix) || entry.key == keepScope)
            entry.key: entry.value,
      },
    );
  }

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
