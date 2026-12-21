import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'source_config.dart';
import 'structural_config_diff.dart';

typedef Document = Map<String, dynamic>;

const globalScope = 'global';
String profileScope(int id, String owner) => '$id/$owner';

Document editsIn(Document store, String scope) =>
    Map<String, dynamic>.from(store[scope] as Map? ?? const {});

Document putEdits(Document store, String scope, Document edits) {
  final result = {...store}..remove(scope);
  if (edits.isNotEmpty) result[scope] = edits;
  return result;
}

List<String> pathOf(String key) => List<String>.from(jsonDecode(key) as List);
dynamic valueAt(dynamic root, Iterable<String> path) {
  for (final part in path) {
    if (root is List) {
      final i = int.tryParse(part);
      if (i == null || i < 0 || i >= root.length) return null;
      root = root[i];
    } else if (root is Map) {
      root = root[part];
    } else {
      return null;
    }
  }
  return root;
}

// Lists of nodes have stable names. A source/normalized/detail lookup must
// never compare two unrelated nodes simply because they share an index.
List<String>? correspondingPath(
  Document current,
  dynamic other,
  List<String> path,
) {
  if (path.length < 2 ||
      !{'proxies', 'proxy-groups', 'listeners'}.contains(path.first)) {
    return path;
  }
  final name = valueAt(current, [...path.take(2), 'name']);
  final list = valueAt(other, path.take(1));
  if (name is! String || list is! List) return null;
  final rows = current[path.first];
  if (rows is! List ||
      rows.where((row) => row is Map && row['name'] == name).length != 1) {
    return null;
  }
  int? match;
  for (final (i, row) in list.indexed) {
    if (row is Map && row['name'] == name) {
      if (match != null) return null;
      match = i;
    }
  }
  return match == null ? null : [path.first, '$match', ...path.skip(2)];
}

String _fingerprint(dynamic value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

const _named = {'proxies', 'proxy-groups', 'listeners'};
Map<String, Document>? _byName(List items) {
  final indexed = <String, Document>{};
  for (final item in items) {
    if (item is! Map ||
        item['name'] is! String ||
        indexed.containsKey(item['name'])) {
      return null;
    }
    indexed[item['name'] as String] = Document.from(item);
  }
  return indexed;
}

/// Persist only changed leaves. A node edit follows its name through provider
/// refreshes. Ambiguous replacements of ordered rules or renamed nodes must
/// be reconfirmed when the upstream list changes.
Iterable<StructuralChange> _leafChanges(StructuralChange change) sync* {
  final next = change.value;
  final p = change.path;
  // A new provider is a unit. A new policy/hosts map is a collection
  // of independent edits, even when this particular profile has no map.
  if (next is Map &&
      next.isNotEmpty &&
      !(p.length == 2 &&
          const {'proxy-providers', 'rule-providers'}.contains(p.first))) {
    for (final e in next.entries) {
      yield* _leafChanges(
        StructuralChange.set([...p, e.key as String], e.value),
      );
    }
  } else {
    yield change;
  }
}

Document makeEdits(Document inherited, Document draft) {
  final edits = <String, dynamic>{};
  for (final change in diffStructuralChanges(
    inherited,
    draft,
  ).expand(_leafChanges)) {
    final path = change.path;
    final key = jsonEncode(path);
    final old = valueAt(inherited, path);
    final next = change.value;
    if (_named.contains(path.last) &&
        (old == null || old is List) &&
        next is List &&
        next.isNotEmpty) {
      final before = _byName(old as List? ?? const []);
      final after = _byName(next);
      if (before != null && after != null) {
        final nodes = <String, dynamic>{};
        for (final name in before.keys.where(after.containsKey)) {
          final changes = makeEdits(before[name]!, after[name]!);
          if (changes.isNotEmpty) nodes[name] = changes;
        }
        final removed = before.keys
            .where((name) => !after.containsKey(name))
            .toList();
        final added = after.keys
            .where((name) => !before.containsKey(name))
            .toList();
        final natural = [...before.keys.where(after.containsKey), ...added];
        edits[key] = {
          'nodes': nodes,
          if (old == null) 'allowMissing': true,
          if (removed.isNotEmpty) 'removed': removed,
          if (added.isNotEmpty)
            'add': {for (final name in added) name: after[name]},
          if (!deepConfigEquals(natural, after.keys.toList()))
            'order': after.keys.toList(),
        };
        continue;
      }
    }
    edits[key] = {
      if (path.length == 2 &&
          const {'proxy-providers', 'rule-providers'}.contains(path.first) &&
          old == null &&
          next is Map)
        'newProvider': true,
      if (path.length > 2 &&
          const {'rule-providers', 'proxy-providers'}.contains(path.first))
        'existingProvider': true,
      if (change.type == StructuralChangeType.remove)
        'remove': true
      else
        'set': next,
      if (old is List &&
          (_named.contains(path.last) ||
              path.first == 'rules' ||
              path.first == 'sub-rules'))
        'base': _fingerprint(old),
    };
  }
  return edits;
}

Document overlayEdits(Document base, Document edits, {Set<String>? conflicts}) {
  if (edits.isEmpty) return base;
  final changes = <StructuralChange>[];
  for (final entry in edits.entries) {
    final path = pathOf(entry.key);
    final edit = entry.value as Map;
    final old = valueAt(base, path);
    if (edit['newProvider'] == true && old != null) {
      conflicts?.add(entry.key);
      continue;
    }
    if (edit['existingProvider'] == true &&
        valueAt(base, path.take(2)) is! Map) {
      conflicts?.add(entry.key);
      continue;
    }
    if (edit.containsKey('base') && edit['base'] != _fingerprint(old)) {
      conflicts?.add(entry.key);
      continue;
    }
    if (edit['nodes'] case final Map nodes) {
      final index = old is List
          ? _byName(old)
          : old == null && edit['allowMissing'] == true
          ? <String, Document>{}
          : null;
      if (index == null) {
        conflicts?.add(entry.key);
        continue;
      }
      for (final node in nodes.entries) {
        final name = node.key as String;
        if (!index.containsKey(name)) {
          conflicts?.add(entry.key);
          continue;
        }
        index[name] = overlayEdits(
          index[name]!,
          Document.from(node.value as Map),
        );
      }
      for (final name in edit['removed'] as List? ?? []) {
        index.remove(name);
      }
      final added = edit['add'] as Map? ?? {};
      for (final entryToAdd in added.entries) {
        final name = entryToAdd.key as String;
        if (index.containsKey(name)) {
          conflicts?.add(entry.key);
          continue;
        }
        index[name] = Document.from(entryToAdd.value as Map);
      }
      final names = <String>{
        ...List<String>.from(edit['order'] as List? ?? []),
        ...index.keys,
      };
      changes.add(
        StructuralChange.set(path, [
          for (final name in names)
            if (index.containsKey(name)) index[name],
        ]),
      );
    } else if (edit['remove'] == true) {
      changes.add(StructuralChange.remove(path));
    } else if (edit.containsKey('set')) {
      changes.add(StructuralChange.set(path, edit['set']));
    }
  }
  return applyStructuralChanges(base, changes);
}

String sourceVersion(List<int> bytes, String? script) =>
    '${sha256.convert(bytes)}/${sha256.convert(utf8.encode(script ?? ''))}';

class UnverifiedScript implements Exception {
  const UnverifiedScript();
}

class RuntimeInput {
  const RuntimeInput(
    this.parts,
    this.store,
    this.scope, {
    this.script = false,
    this.version,
    this.scriptResult,
    this.template = false,
  });
  final String? version;
  final Document? scriptResult;
  final bool template;

  Document reuseScript(String expectedScope, String expectedVersion) {
    if (!script ||
        scriptResult == null ||
        version != expectedVersion ||
        scope != expectedScope ||
        parts == null) {
      throw const UnverifiedScript();
    }
    return scriptResult!;
  }

  final MihomoSnapshotParts? parts;
  final Document store;
  final String scope;
  final bool script;
}
