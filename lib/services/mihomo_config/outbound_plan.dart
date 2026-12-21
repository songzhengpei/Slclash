import 'runtime_document.dart';
import 'runtime_draft.dart';
import 'runtime_edits.dart';
import 'runtime_evidence.dart';
import 'structural_config_diff.dart';

const _builtins = [
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
];
const _rulesPath = ['rules'];

String? _name(dynamic value) =>
    value is String && value.isNotEmpty ? value : null;
List _list(dynamic value) => value is List ? value : const [];
String? _mode(dynamic value) => switch (_name(value)?.toLowerCase()) {
  'direct' => 'direct',
  'rule' => 'rule',
  'global' => 'global',
  _ => null,
};

/// Follow ParseRulePayload's first two comma-separated fields. A MATCH can
/// still be skipped (PASS or unsupported UDP), so this is a declared target.
String? _match(dynamic line) {
  if (line is! String) return null;
  final comma = line.indexOf(',');
  if (comma < 0 || line.substring(0, comma).trim().toUpperCase() != 'MATCH') {
    return null;
  }
  final end = line.indexOf(',', comma + 1);
  return _name(line.substring(comma + 1, end == -1 ? null : end).trim());
}

class OutboundGroup {
  OutboundGroup._(
    this.name,
    Map row,
    this.saved,
    Map? observation,
    List<String> targets,
    Set<String> declared,
    Set<String> providers,
  ) {
    kind = _name(row['type']);
    fallback = _name(row['empty-fallback']) ?? 'COMPATIBLE';
    members = _list(row['proxies']).whereType<String>().toList();
    final includeProviders =
        row['include-all'] == true || row['include-all-providers'] == true;
    final includeNodes =
        row['include-all'] == true || row['include-all-proxies'] == true;
    final Iterable use = includeProviders ? providers : _list(row['use']);
    hasProvider = use.isNotEmpty;
    includesProxies = includeNodes;
    dynamicMembers =
        hasProvider ||
        includeNodes ||
        _name(row['exclude-filter']) != null ||
        _name(row['exclude-type']) != null;
    missingReference =
        use.any((v) => !providers.contains(v)) ||
        members.any((v) => !declared.contains(v)) ||
        !declared.contains(fallback);
    empty = !includeNodes && members.isEmpty && use.isEmpty;
    final selected =
        saved ?? (kind == 'select' ? _name(row['default-selected']) : null);
    choiceMissing =
        selected != null && !dynamicMembers && !members.contains(selected);
    declaredChoice = selected;
    final count = observation?['members'];
    if (count is int && count >= 0) {
      effectiveCount = count;
      fallbackOnly = observation?['fallbackOnly'] == true;
      if (kind == 'select') {
        final index = observation?['selected'];
        if (index is int && index >= 0 && index < targets.length) {
          observed = targets[index];
        }
        dynamicChoice = observation?['dynamic'] == true;
      }
    }
  }

  final String name;
  late final List<String> members;
  late final bool hasProvider, includesProxies;
  final String? saved;
  late final String? kind, declaredChoice;
  late final String fallback;
  late final bool dynamicMembers, missingReference, empty, choiceMissing;
  int? effectiveCount;
  String? observed;
  bool fallbackOnly = false, dynamicChoice = false;

  bool get selectable =>
      !empty &&
      !missingReference &&
      !choiceMissing &&
      !fallbackOnly &&
      effectiveCount != 0 &&
      const {'select', 'url-test', 'fallback', 'load-balance'}.contains(kind);
}

class OutboundPlan {
  OutboundPlan({
    required RuntimeDocument document,
    required Document projected,
    Document readback = const {},
    this.sizes = ProviderSizes.unknown,
    Map<String, String> selections = const {},
  }) : _snapshot = document {
    final raw = document.input.parts?.source;
    sourceKnown = raw != null;
    sourceSpecifiesRules = raw?.containsKey('rules') == true;
    if (raw?['rules'] case final List source) sourceCount = source.length;
    sourceMode = _mode(raw?['mode']);
    mode = _mode(projected['mode']);
    observedMode = _mode(valueAt(readback, ['live', 'mode']));
    final count = valueAt(readback, ['parsedCounts', 'rules']);
    if (count is int && count >= 0) parsedCount = count;
    final lines = projected['rules'];
    if (lines is List &&
        lines.every((item) => item is String && item.contains(','))) {
      rules = lines.cast<String>();
      for (final line in lines) {
        match = _match(line);
        if (match != null) break;
      }
    }
    conflict = document.conflicts.contains('["rules"]');
    final nodes = _list(projected['proxies']);
    final rows = _list(projected['proxy-groups']);
    final names = <String>{..._builtins};
    final duplicates = <String>{};
    final targets = [..._builtins];
    for (final row in [...nodes, ...rows]) {
      final name = row is Map ? _name(row['name']) : null;
      if (name == null) continue;
      targets.add(name);
      if (!names.add(name)) duplicates.add(name);
    }
    names.removeAll(duplicates);
    final declared = projected['proxy-providers'];
    final providers = declared is Map
        ? declared.keys.whereType<String>().toSet()
        : <String>{};
    providerCount = providers.length;
    final ruleProviders = projected['rule-providers'];
    ruleProviderCount = ruleProviders is Map ? ruleProviders.length : 0;
    final report = readback['outboundGroups'];
    // Encounter order is the order in the submitted YAML, captured before
    // Mihomo topologically sorts groups. Never map an old index into a draft.
    final verified =
        report is List &&
        report.length == rows.length + 1 &&
        targets.length == nodes.length + rows.length + _builtins.length &&
        duplicates.isEmpty;
    void addGroup(int i, String name, Map row) {
      final info = verified ? report[i] : null;
      final group = OutboundGroup._(
        name,
        row,
        _name(selections[name]),
        info is Map ? info : null,
        targets,
        names,
        providers,
      );
      groups.add(group);
    }

    for (final (i, row) in rows.indexed) {
      if (row is! Map) continue;
      final name = _name(row['name']);
      if (name != null && names.contains(name)) addGroup(i, name, row);
    }
    if (!names.contains('GLOBAL') && (mode == 'global' || match == 'GLOBAL')) {
      addGroup(rows.length, 'GLOBAL', {
        'type': 'select',
        'proxies': ['DIRECT', 'REJECT', ...targets.skip(_builtins.length)],
      });
    }
    // Resolve possible proxy paths in linear time. Direct-only groups,
    // broken references and empty cycles cannot supply a proxy route.
    final routes = <String>{};
    for (final row in nodes.whereType<Map>()) {
      final name = _name(row['name']);
      final kind = _name(row['type']);
      if (name == null ||
          kind == null ||
          !names.contains(name) ||
          const {'direct', 'dns', 'reject', 'rematch'}.contains(kind)) {
        continue;
      }
      routes.add(name);
      if (_safeTarget(name)) candidateKinds[name] = kind;
    }
    final hasProxy = routes.isNotEmpty;
    final parents = <String, List<String>>{};
    for (final group in groups) {
      if (!group.selectable) continue;
      if (group.hasProvider || group.includesProxies && hasProxy) {
        routes.add(group.name);
      }
      for (final member in group.members) {
        (parents[member] ??= []).add(group.name);
      }
    }
    final queue = routes.toList();
    for (int i = 0; i < queue.length; i++) {
      for (final parent in parents[queue[i]] ?? const <String>[]) {
        if (routes.add(parent)) queue.add(parent);
      }
    }
    for (final group in groups) {
      if (routes.contains(group.name) &&
          group.name != 'GLOBAL' &&
          _safeTarget(group.name)) {
        candidateKinds[group.name] = group.kind!;
        candidateGroups.add(group.name);
      }
    }
    candidates = [
      ...candidateGroups,
      ...candidateKinds.keys.where((k) => !candidateGroups.contains(k)),
    ];
    matchMissing = match != null && match != 'GLOBAL' && !names.contains(match);
  }

  static final _unsafeName = RegExp(r'[,\x00-\x1f\x7f]');
  static bool _safeTarget(String value) =>
      value == value.trim() && !value.contains(_unsafeName);

  final RuntimeDocument _snapshot;
  late final bool sourceKnown, sourceSpecifiesRules, conflict, matchMissing;
  late final String? mode, sourceMode, observedMode;
  final ProviderSizes sizes;
  late final int providerCount, ruleProviderCount;
  int? sourceCount, parsedCount;
  List<String>? rules;
  String? match;
  final groups = <OutboundGroup>[];
  late final List<String> candidates;
  final candidateKinds = <String, String>{};
  final candidateGroups = <String>{};

  bool get missingDefault => mode == 'rule' && rules != null && match == null;

  bool _local(RuntimeDraft draft) =>
      identical(draft.document, _snapshot) &&
      !draft.global &&
      sourceKnown &&
      draft.scope == draft.document.input.scope &&
      draft.inherited['rules'] is List &&
      !conflict &&
      deepConfigEquals(draft.values['rules'], rules);

  // Only restore a single added MATCH. Never remove unrelated local rule edits.
  bool canRestore(RuntimeDraft draft) {
    final inherited = draft.inherited['rules'];
    return _local(draft) &&
        match != null &&
        rules != null &&
        inherited is List &&
        rules!.length == inherited.length + 1 &&
        rules!.last == 'MATCH,$match' &&
        deepConfigEquals(rules!.take(inherited.length).toList(), inherited);
  }

  bool canAppend(RuntimeDraft draft) =>
      _local(draft) && missingDefault && candidates.isNotEmpty;

  bool stage(RuntimeDraft draft, String? selected) {
    if (selected == null) {
      if (!canRestore(draft)) return false;
      draft.reset(_rulesPath);
    } else {
      if (!canAppend(draft) || !candidates.contains(selected)) return false;
      draft.update(_rulesPath, [...rules!, 'MATCH,$selected']);
    }
    return true;
  }
}

OutboundPlan? projectedOutbound(
  RuntimeProjection projection,
  Document readback,
  Map<String, String> selections,
) {
  final proposed = projection.proposed;
  if (proposed == null) return null;
  return OutboundPlan(
    document: projection.draft.document,
    projected: proposed,
    sizes: projection.providerSizes(readback),
    readback: projection.previous || !identical(proposed, projection.saved)
        ? const {}
        : readback,
    selections: selections,
  );
}
