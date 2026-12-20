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
Document makeEdits(Document inherited, Document draft) {
  final edits = <String, dynamic>{};
  for (final change in diffStructuralChanges(inherited, draft)) {
    final path = change.path;
    final key = jsonEncode(path);
    final old = valueAt(inherited, path);
    final next = change.value;
    if (_named.contains(path.last) && old is List && next is List) {
      final before = _byName(old);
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
      final index = old is List ? _byName(old) : null;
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

class RuntimeInput {
  const RuntimeInput(this.parts, this.store, this.scope, {this.script = false});
  final MihomoSnapshotParts? parts;
  final Document store;
  final String scope;
  final bool script;
}
