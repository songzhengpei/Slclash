import 'dart:convert';

import 'package:fl_clash/models/models.dart';

import 'runtime_document.dart';
import 'runtime_edits.dart';
import 'structural_config_diff.dart';

/// A single transaction shared by the form and the text editor. Keep previously
/// explicit values even when today's subscription coincidentally matches them.
class RuntimeDraft {
  RuntimeDraft(this.document, this.settings) {
    scope = document.input.scope;
    _load();
  }

  final RuntimeDocument document;
  final Config settings;
  late String scope;
  late Document inherited;
  late Document initial;
  late Document values;
  final Set<String> resetKeys = {};
  final Set<String> _fixed = {};
  Set<String> get pinned {
    final keys = {..._fixed};
    for (final pin in _namedPins.map(pathOf)) {
      final rows = values[pin.first];
      if (rows is! List) continue;
      final i = rows.indexWhere((r) => r is Map && r['name'] == pin[1]);
      final path = [pin.first, '$i', ...pin.skip(2)];
      if (i >= 0 && namedRow(values, path) == pin[1]) {
        keys.add(jsonEncode(path));
      }
    }
    return keys;
  }

  bool isPinned(List<String> path) => pinned.contains(jsonEncode(path));
  final Set<String> _namedPins = {};
  final Set<String> _namedResets = {};
  bool get changesTemplate => false;
  String get templateDescription => '';
  bool resetAll = false;
  bool get global => scope == globalScope;
  Document get store => settings.runtimeOverrides;
  Document get existing =>
      global ? globalFor(store, document.input.scope) : editsIn(store, scope);

  void _load() {
    inherited = document.forScope(scope, store);
    initial = overlayEdits(
      inherited,
      existing,
      global: global,
      ownerScope: document.input.scope,
    );
    values = deepCopyConfigValue(initial) as Document;
    resetAll = false;
    resetKeys.clear();
    _namedResets.clear();
    _namedPins.clear();
    _fixed.clear();
  }

  void switchScope(bool all) {
    scope = all ? globalScope : document.input.scope;
    _load();
  }

  void reset([List<String>? path]) {
    if (path == null) {
      resetAll = true;
      _namedResets.clear();
      _namedPins.clear();
      _fixed.clear();
      values = deepCopyConfigValue(inherited) as Document;
      return;
    }
    final name = namedRow(values, path);
    if (name != null) {
      _namedResets.add(jsonEncode([path.first, name, ...path.skip(2)]));
    }
    final mapped = correspondingPath(values, inherited, path);
    if (name != null && path.length == 2) {
      final rows = inherited[path.first];
      // Ambiguous upstream names cannot be treated as an insertion.
      if (mapped == null &&
          rows is List &&
          rows.any((r) => r is Map && r['name'] == name)) {
        return;
      }
      resetKeys.add(jsonEncode(path));
      update(
        path,
        mapped == null ? null : deepCopyConfigValue(valueAt(inherited, mapped)),
        remove: mapped == null,
      );
      return;
    }
    if (mapped == null) return;
    final key = jsonEncode(path);
    resetKeys.add(key);
    _fixed.removeWhere(
      (k) => deepConfigEquals(pathOf(k).take(path.length).toList(), path),
    );
    final parent = valueAt(inherited, mapped.take(mapped.length - 1));
    if (parent is Map && parent.containsKey(path.last)) {
      update(path, deepCopyConfigValue(parent[path.last]));
    } else {
      update(path, null, remove: true);
    }
  }

  // An explicit same-value edit is meaningful when upstream changes later.
  // Never turn a named row or an entire list into a scalar override.
  void pin(List<String> path) {
    if (path.isEmpty || platformField(path, values)) return;
    final name = namedRow(values, path);
    if (name != null && path.length > 2) {
      final target = valueAt(values, path);
      final parent = valueAt(values, path.take(path.length - 1));
      if (target is Map ||
          target is List ||
          parent is! Map ||
          !parent.containsKey(path.last)) {
        return;
      }
      _namedPins.add(jsonEncode([path.first, name, ...path.skip(2)]));
      return;
    }
    dynamic parent = values;
    for (final field in path) {
      if (parent is! Map || !parent.containsKey(field)) return;
      parent = parent[field];
    }
    if (parent is List || parent is Map) return;
    _fixed.add(jsonEncode(path));
  }

  void update(List<String> path, dynamic value, {bool remove = false}) {
    final name = namedRow(values, path);
    if (name != null) {
      final stable = [path.first, name, ...path.skip(2)];
      _namedPins.removeWhere(
        (k) => deepConfigEquals(pathOf(k).take(stable.length).toList(), stable),
      );
    }
    _fixed.removeWhere(
      (k) => deepConfigEquals(pathOf(k).take(path.length).toList(), path),
    );
    final parent = valueAt(values, path.take(path.length - 1));
    if (parent is List) {
      final index = int.parse(path.last);
      if (remove) {
        parent.removeAt(index);
      } else if (index == parent.length) {
        parent.add(value);
      } else {
        parent[index] = value;
      }
    } else if (parent is Map) {
      if (remove) {
        parent.remove(path.last);
      } else {
        parent[path.last] = value;
      }
    }
  }

  List<StructuralChange> get changes => diffStructuralChanges(initial, values);

  Document get pending {
    final edits = makeEdits(inherited, values);
    bool prefix(List<String> a, List<String> b) =>
        a.length <= b.length && deepConfigEquals(b.take(a.length).toList(), a);
    final changed = changes;
    final reset = resetKeys.map(pathOf).toList();
    final named = <String>{};
    for (final section in namedCollections) {
      final key = jsonEncode([section]);
      final previous = resetAll || resetKeys.contains(key)
          ? <String, dynamic>{}
          : Document.from(existing[key] as Map? ?? {});
      if (previous['nodes'] == null &&
          !_namedPins.any((k) => pathOf(k).first == section)) {
        continue;
      }
      named.add(key);
      if (!changed.any((c) => c.path.first == section) &&
          !_namedResets.any((k) => pathOf(k).first == section) &&
          !_namedPins.any((k) => pathOf(k).first == section)) {
        edits[key] = previous;
        continue;
      }
      final merged = mergeNamedIntent(
        section: section,
        inherited: inherited,
        initial: initial,
        values: values,
        previous: previous,
        fresh: Document.from(edits[key] as Map? ?? {}),
        resets: _namedResets,
        pins: _namedPins,
      );
      if (merged.isEmpty) {
        edits.remove(key);
      } else {
        edits[key] = merged;
      }
    }
    if (!resetAll) {
      for (final entry in existing.entries) {
        if (named.contains(entry.key)) continue;
        final path = pathOf(entry.key);
        if (reset.any((p) => prefix(p, path)) ||
            changed.any((c) => prefix(c.path, path) || prefix(path, c.path))) {
          continue;
        }
        edits[entry.key] = entry.value;
      }
    }
    for (final key in _fixed) {
      final path = pathOf(key);
      final parent = valueAt(values, path.take(path.length - 1));
      if (parent is Map &&
          parent.containsKey(path.last) &&
          !edits.containsKey(key)) {
        edits[key] = {
          if (path.length > 2 &&
              {'proxy-providers', 'rule-providers'}.contains(path.first))
            ...providerGuard(inherited, path),
          'set': parent[path.last],
        };
      }
    }
    return edits;
  }

  bool get dirty => !deepConfigEquals(existing, pending);
  Document get proposed => global
      ? forRecipients({document.input.scope})
      : putEdits(store, scope, pending);

  // Reassignment is only possible for a newly entered sensitive key.
  // An existing password inside a named collection is never re-authorized
  // by editing another row (even when both profiles share a server and name).
  bool allowsRecipient(String target) {
    if (target == document.input.scope) return true;
    final prior = existing;
    final other = globalFor(store, target);
    return !pending.entries.any(
      (e) =>
          sensitiveOverride(e.key, e.value) &&
          !deepConfigEquals(prior[e.key], e.value) &&
          (prior.containsKey(e.key) && sensitiveOverride(e.key, prior[e.key]) ||
              other.containsKey(e.key) &&
                  sensitiveOverride(e.key, other[e.key])),
    );
  }

  // A credential cannot be moved onto another profile's edited endpoint.
  // Keep the public entry intact and surface the collision in the trial.
  Set<String> get endpointConflicts {
    if (!global) return const {};
    final shared = editsIn(store, globalScope);
    final changes = pending;
    final keys = <String>{};
    for (final key in changes.keys) {
      final old = shared[key];
      final edit = changes[key];
      if (old is! Map || edit is! Map || !sensitiveOverride(key, edit)) {
        continue;
      }
      if (edit['nodes'] is! Map || old['nodes'] is! Map) continue;
      for (final node in (edit['nodes'] as Map).entries) {
        final existing = old['nodes'][node.key];
        final identity = old['identities']?[node.key];
        if (existing is! Map ||
            !changesEndpoint(
              Document.from(existing),
              type: identity is Map ? identity['type'] : null,
            )) {
          continue;
        }
        if ((node.value as Map).entries.any(
          (e) => sensitiveOverride(e.key as String, e.value),
        )) {
          keys.add(key);
        }
      }
    }
    return keys;
  }

  Document forRecipients(Set<String> recipients) {
    final owner = document.input.scope;
    final prior = existing;
    final next = pending;
    var result = store;
    final common = editsIn(store, globalScope);
    final priv = editsIn(store, restrictedScope(owner));
    final incompatible = endpointConflicts;
    for (final key in {...prior.keys, ...next.keys}) {
      if (deepConfigEquals(prior[key], next[key])) continue;
      if (incompatible.contains(key)) continue;
      dynamic edited = next[key];
      final wasBound = priv.containsKey(key);
      if (edited == null) {
        if (wasBound) {
          priv.remove(key);
          if (resetAll || resetKeys.contains(key)) common.remove(key);
        } else {
          common.remove(key);
        }
        continue;
      }
      final parts = splitNamedEdits(edited);
      if (parts != null && (wasBound || parts.restricted.isNotEmpty)) {
        if (parts.shared.isEmpty) {
          common.remove(key);
        } else {
          common[key] = parts.shared;
        }
        if (parts.restricted.isEmpty) {
          priv.remove(key);
          continue;
        }
        edited = parts.restricted;
      }
      if (!sensitiveOverride(key, edited) && !wasBound) {
        common[key] = edited;
        continue;
      }
      final targets = sensitiveOverride(key, edited) ? recipients : {owner};
      for (final target in targets) {
        if (!allowsRecipient(target)) throw StateError('restricted target');
        final keyScope = restrictedScope(target);
        final bucket = target == owner ? priv : editsIn(result, keyScope);
        bucket[key] = {
          ...Document.from(edited as Map),
          'owners': [target],
        };
        if (target != owner) result = putEdits(result, keyScope, bucket);
      }
    }
    return putEdits(
      putEdits(result, globalScope, common),
      restrictedScope(owner),
      priv,
    );
  }

  Document get resolved => document.resolve(proposed);
}
