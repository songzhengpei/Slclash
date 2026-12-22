import 'source_config.dart';

enum FieldSource { profile, appDefault, globalOverride, profileOverride }

class EffectiveField<T> {
  const EffectiveField({
    required this.value,
    required this.source,
    this.sourceValue,
    this.appDefaultValue,
    this.constraint,
    this.liveNote,
  });
  final T value;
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
  EffectiveConfig({
    required this.resolved,
    required this.yaml,
    required MihomoConfigMap source,
    required MihomoConfigMap defaults,
    required Map<String, FieldSource> origins,
    required Map<String, String> constraints,
    this.scopeKey,
  }) : _source = source,
       _defaults = defaults,
       _origins = origins,
       _constraints = constraints;

  final MihomoConfigMap resolved;
  final String yaml;
  final String? scopeKey;
  final MihomoConfigMap _source;
  final MihomoConfigMap _defaults;
  final Map<String, FieldSource> _origins;
  final Map<String, String> _constraints;

  bool get isMinimalNoRules =>
      resolved['mode'] == 'rule' && (resolved['rules'] as List).isEmpty;

  // YAML collections arrive as List<dynamic> even for a string-only field.
  EffectiveField<T> field<T>(List<String> path) {
    dynamic typed(dynamic value) => value is List && T == (List<String>)
        ? List<String>.unmodifiable(value)
        : value;
    final sourceValue = _read(_source, path);
    FieldSource? origin;
    for (var n = path.length; n > 0 && origin == null; n--) {
      origin = _origins[path.take(n).join('.')];
    }
    return EffectiveField<T>(
      value: typed(_read(resolved, path)) as T,
      source:
          origin ??
          (sourceValue == null ? FieldSource.appDefault : FieldSource.profile),
      sourceValue: typed(sourceValue) as T?,
      appDefaultValue: typed(_read(_defaults, path)) as T?,
      constraint: _constraints[path.join('.')],
    );
  }
}
