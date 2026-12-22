import 'source_config.dart';

enum FieldSource {
  profile,
  coreDefault,
  appDefault,
  globalOverride,
  profileOverride,
}

class EffectiveField<T> {
  const EffectiveField({
    required this.value,
    required this.source,
    required this.configuredValue,
    this.sourceValue,
    this.appDefaultValue,
    this.constraint,
    this.liveNote,
  });
  final T value;
  final T configuredValue;
  final FieldSource source;
  final T? sourceValue;
  final T? appDefaultValue;
  final String? constraint;
  final String? liveNote;
  bool get overridden =>
      source == FieldSource.globalOverride ||
      source == FieldSource.profileOverride;
}

dynamic _read(Map root, List<String> path) {
  dynamic node = root;
  for (final key in path) {
    if (node is! Map) return null;
    node = node[key];
  }
  return node;
}

class EffectiveConfig {
  // Mihomo applies these defaults without adding keys to the source document.
  static const _snifferDefaults = {
    'sniffer.override-destination': true,
    'sniffer.force-dns-mapping': true,
    'sniffer.parse-pure-ip': true,
  };

  EffectiveConfig({
    required this.resolved,
    required this.yaml,
    required MihomoConfigMap source,
    required MihomoConfigMap defaults,
    required Map<String, FieldSource> origins,
    required Set<String> mergedMaps,
    required Map<String, String> constraints,
    required MihomoConfigMap configured,
    this.scopeKey,
  }) : _source = source,
       _defaults = defaults,
       _origins = origins,
       _mergedMaps = mergedMaps,
       _constraints = constraints,
       _configured = configured;

  final MihomoConfigMap resolved;
  final String yaml;
  final String? scopeKey;
  final MihomoConfigMap _source;
  final MihomoConfigMap _configured;
  final MihomoConfigMap _defaults;
  final Map<String, FieldSource> _origins;
  final Set<String> _mergedMaps;
  final Map<String, String> _constraints;

  int overrideCount(FieldSource source) =>
      _origins.values.where((origin) => origin == source).length;

  bool get isMinimalNoRules =>
      resolved['mode'] == 'rule' && (resolved['rules'] as List).isEmpty;

  // YAML collections arrive as List<dynamic> even for a string-only field.
  EffectiveField<T> field<T>(List<String> path) {
    final key = path.join('.');
    dynamic typed(dynamic value) {
      if (value is! List || T != (List<String>)) return value;
      // Raw YAML can mix numeric ports and string ranges in one list.
      if (key.startsWith('sniffer.sniff.') && key.endsWith('.ports')) {
        return List<String>.unmodifiable(value.map((p) => p.toString()));
      }
      return List<String>.unmodifiable(value);
    }

    T safe(dynamic raw) {
      if (raw == null && T == (List<String>)) return const <String>[] as T;
      if (raw == null && T == (Map<String, dynamic>)) {
        return const <String, dynamic>{} as T;
      }
      final value = typed(raw);
      if (value is T) return value;
      throw FormatException('Invalid field ${path.join('.')}');
    }

    final value = safe(_read(resolved, path) ?? _snifferDefaults[key]);
    final sourceValue = _read(_source, path);
    FieldSource? origin = _mergedMaps.contains(key)
        ? FieldSource.profileOverride
        : null;
    for (var n = path.length; n > 0 && origin == null; n--) {
      origin = _origins[path.take(n).join('.')];
    }
    return EffectiveField<T>(
      value: value,
      configuredValue: _configured.containsKey(key)
          ? safe(_configured[key])
          : value,
      source:
          origin ??
          (sourceValue == null ? FieldSource.coreDefault : FieldSource.profile),
      sourceValue: typed(sourceValue) as T?,
      appDefaultValue: typed(_read(_defaults, path)) as T?,
      constraint: _constraints[path.join('.')],
    );
  }
}
