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
  final Set<String> pinned = {};
  bool resetAll = false;
  bool get global => scope == globalScope;
  Document get store => settings.runtimeOverrides;
  Document get existing => editsIn(store, scope);

  void _load() {
    inherited = document.forScope(scope, store);
    initial = overlayEdits(inherited, existing);
    values = deepCopyConfigValue(initial) as Document;
    resetAll = false;
    resetKeys.clear();
    pinned.clear();
  }

  void switchScope(bool all) {
    scope = all ? globalScope : document.input.scope;
    _load();
  }

  void reset([List<String>? path]) {
    if (path == null) {
      resetAll = true;
      pinned.clear();
      values = deepCopyConfigValue(inherited) as Document;
      return;
    }
    final mapped = correspondingPath(values, inherited, path);
    if (mapped == null) return;
    final key = jsonEncode(path);
    resetKeys.add(key);
    pinned.removeWhere(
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
    dynamic parent = values;
    for (final field in path) {
      if (parent is! Map || !parent.containsKey(field)) return;
      parent = parent[field];
    }
    if (parent is List || parent is Map) return;
    pinned.add(jsonEncode(path));
  }

  void update(List<String> path, dynamic value, {bool remove = false}) {
    pinned.removeWhere(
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
    if (!resetAll) {
      for (final entry in existing.entries) {
        final path = pathOf(entry.key);
        if (reset.any((p) => prefix(p, path)) ||
            changed.any((c) => prefix(c.path, path) || prefix(path, c.path))) {
          continue;
        }
        edits[entry.key] = entry.value;
      }
    }
    for (final key in pinned) {
      final path = pathOf(key);
      final parent = valueAt(values, path.take(path.length - 1));
      if (parent is Map &&
          parent.containsKey(path.last) &&
          !edits.containsKey(key)) {
        edits[key] = {
          if (path.length > 2 &&
              {'proxy-providers', 'rule-providers'}.contains(path.first))
            'existingProvider': true,
          'set': parent[path.last],
        };
      }
    }
    return edits;
  }

  bool get dirty => !deepConfigEquals(existing, pending);
  Document get proposed => putEdits(store, scope, pending);
  Document get resolved => document.resolve(proposed);
}
