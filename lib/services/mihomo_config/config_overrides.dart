import 'package:collection/collection.dart';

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
  'ipv6',
  'sniffer.enable',
  'mixed-port',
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

bool _allowed(String key, dynamic value) {
  if (!globalAllowedKeys.contains(key)) return false;
  return switch (key) {
    'dns.nameserver' || 'dns.fallback' || 'dns.default-nameserver' =>
      value is List &&
          value.every(
            (item) =>
                item is String &&
                !item.contains('@') &&
                !RegExp(
                  r'[?&](token|password|secret|key)=',
                  caseSensitive: false,
                ).hasMatch(item),
          ),
    'mixed-port' || 'keep-alive-interval' => value is int,
    'external-controller' =>
      value is String &&
          (value.isEmpty || RegExp(r'^127\.0\.0\.1:\d{1,5}$').hasMatch(value)),
    'mode' ||
    'dns.enhanced-mode' ||
    'find-process-mode' ||
    'log-level' ||
    'geodata-loader' ||
    'global-ua' => value is String,
    _ => value is bool,
  };
}

class ProfileOverrideEntry {
  ProfileOverrideEntry({Map<String, dynamic> fields = const {}, this.yamlPatch})
    : fields = _freeze(fields);
  final Map<String, dynamic> fields;
  final String? yamlPatch;

  factory ProfileOverrideEntry.fromJson(Map<String, dynamic> json) =>
      ProfileOverrideEntry(
        fields: json['fields'] ?? const {},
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
    final old = profiles[scope];
    return _replace(
      scope,
      ProfileOverrideEntry(
        fields: {...?old?.fields, key: value},
        yamlPatch: old?.yamlPatch,
      ),
    );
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
