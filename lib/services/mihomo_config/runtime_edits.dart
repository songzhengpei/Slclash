import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'decoder_key.dart';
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

// Keep restricted edits physically separate from the shared defaults. The
// owner token changes on replace/re-import even if the profile id is reused.
String restrictedScope(String owner) => 'restricted/$owner';

Document globalFor(Document store, String owner) {
  final common = editsIn(store, globalScope);
  common.removeWhere(
    (key, value) =>
        value is Map &&
        value['owners'] is List &&
        !(value['owners'] as List).contains(owner),
  );
  for (final entry in editsIn(store, restrictedScope(owner)).entries) {
    final shared = common[entry.key], limited = entry.value;
    if (shared is Map &&
        shared['nodes'] is Map &&
        limited is Map &&
        limited['nodes'] is Map) {
      final nodes = Document.from(shared['nodes'] as Map);
      final ids = Document.from(shared['identities'] as Map? ?? {});
      for (final row in (limited['nodes'] as Map).entries) {
        final name = row.key as String;
        final guard = limited['identities']?[name];
        final public = Document.from(nodes[name] as Map? ?? {});
        // A shared transport change cannot redirect a restricted credential.
        final compatible =
            guard is Map &&
            ids[name] is Map &&
            guard['type'] == ids[name]['type'] &&
            !_redirects(public) &&
            !_changesTransport(public, guard['type']);
        nodes[name] = {
          if (compatible) ...public,
          ...Document.from(row.value as Map),
        };
        ids[name] = public.isNotEmpty && !compatible
            ? {'incompatible': true}
            : guard;
      }
      common[entry.key] = {
        ...Document.from(shared),
        ...Document.from(limited),
        'nodes': nodes,
        'identities': ids,
      };
    } else {
      common[entry.key] = limited;
    }
  }
  return common;
}

// Partition leaf updates before binding a recipient. Private additions,
// removals, protocol switches and endpoint changes stay atomic.
({Document shared, Document restricted})? splitNamedEdits(dynamic edit) {
  if (edit is! Map ||
      edit['nodes'] is! Map ||
      ['add', 'removed', 'order'].any(edit.containsKey)) {
    return null;
  }
  final regular = <String, dynamic>{}, private = <String, dynamic>{};
  for (final node in (edit['nodes'] as Map).entries) {
    final name = node.key as String;
    final leaves = Document.from(node.value as Map);
    final guarded =
        (_changesTransport(leaves, edit['identities']?[name]?['type']) ||
            _redirects(leaves)) &&
        _hasSecrets(leaves);
    for (final leaf in leaves.entries) {
      final group = guarded || sensitiveOverride(leaf.key, leaf.value)
          ? private
          : regular;
      (group[name] ??= <String, dynamic>{})[leaf.key] = leaf.value;
    }
  }
  Document part(Document nodes, {required bool limited}) => nodes.isEmpty
      ? {}
      : {
          'version': 2,
          'nodes': nodes,
          if (edit['allowMissing'] == true) 'allowMissing': true,
          'identities': {
            for (final name in nodes.keys)
              name: !limited && edit['identities']?[name] is Map
                  ? (Document.from(edit['identities'][name] as Map)
                      ..remove('peer'))
                  : edit['identities']?[name],
          },
        };
  return (
    shared: part(regular, limited: false),
    restricted: part(private, limited: true),
  );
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

const namedCollections = {'proxies', 'proxy-groups', 'listeners'};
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

// A list index is a display coordinate, never a durable row identity.
String? namedRow(Document values, List<String> path) {
  if (path.length < 2 || !namedCollections.contains(path.first)) return null;
  final rows = values[path.first];
  final name = valueAt(values, [...path.take(2), 'name']);
  if (name is! String ||
      rows is! List ||
      rows.where((e) => e is Map && e['name'] == name).length != 1) {
    return null;
  }
  return name;
}

final privateFieldPattern = RegExp(
  r'(^|[-_])(seed|short-id|ca|auth|authentication|pass|password|passwd|users?|username|secret|token|uuid|key|psk|certificate|cert|cookie|headers?|tls-crypt|obfs|url|private|ss-config|vmess-config|global-ua|override-expr)([-_]|$)',
  caseSensitive: false,
  unicode: true,
);

bool privateOptionName(String name) =>
    privateFieldPattern.hasMatch(_optionName(name));

bool _privateData(dynamic v) {
  if (v is Map) {
    return v.entries.any(
      (e) => privateOptionName(e.key.toString()) || _privateData(e.value),
    );
  }
  if (v is List) return v.any(_privateData);
  return v is String && (v.contains('://') || v.contains('-----BEGIN '));
}

bool sensitiveOverride(String key, dynamic edit) {
  if (edit is! Map) return true;
  if (edit['remove'] == true) return false;
  if (edit['nodes'] case final Map nodes) {
    return _privateData(edit['add']) ||
        nodes.values.any(
          (node) =>
              node is! Map ||
              node.entries.any(
                (e) => sensitiveOverride(e.key as String, e.value),
              ),
        );
  }
  return pathOf(key).any(privateOptionName) || _privateData(edit['set']);
}

bool _hasSecrets(Document edits) =>
    edits.entries.any((e) => sensitiveOverride(e.key, e.value));

String _optionName(String key) =>
    key.toLowerCase().replaceAll('ſ', 's').replaceAll('_', '-');

// These protocols may select a different peer or account without changing
// the common (server, port) tuple. Guard both directions: replaying credentials
// on a new peer, and replaying a selector over new upstream credentials.
const _tlsPeer = {'sni', 'skip-cert-verify', 'name-cert-verify', 'fingerprint'};
const _accountTls = {
  'username',
  'tls',
  'certificate',
  'private-key',
  ..._tlsPeer,
};
const _peerSelectors = {
  'http': _accountTls,
  'socks5': {
    'username',
    'tls',
    'certificate',
    'private-key',
    'skip-cert-verify',
    'name-cert-verify',
    'fingerprint',
  },
  'gost-relay': {'forward', ..._accountTls},
  'trusttunnel': {
    'username',
    'quic',
    'certificate',
    'private-key',
    ..._tlsPeer,
  },
  'ssh': {'username', 'host-key', 'host-key-algorithms', 'private-key'},
  'hysteria2': {'ports', 'realm-opts', 'obfs', ..._tlsPeer},
  'tuic': {'ip', 'uuid', 'token', 'disable-sni', ..._tlsPeer},
  'mieru': {'port-range', 'username', 'transport'},
};

bool _changesTransport(Document changes, [Object? type]) =>
    changes.keys.any((key) {
      final p = pathOf(key);
      final field = _optionName(p.first);
      if (type == null
          ? _peerSelectors.values.any((names) => names.contains(field))
          : _peerSelectors[type]?.contains(field) == true) {
        return true;
      }
      if (type == 'http' || type == null) {
        // Changing a custom auth header, or removing a password that used
        // to shadow it, can activate the other authentication mechanism.
        if (field == 'headers' &&
            (p.length == 1 || _optionName(p[1]) == 'proxy-authorization')) {
          return true;
        }
        if (field == 'password') {
          final change = changes[key];
          if (change is! Map ||
              change['remove'] == true ||
              change['set'] == null ||
              change['set'] == '') {
            return true;
          }
        }
      }
      if (field == 'obfs-opts') {
        return p.length == 1 || _optionName(p[1]) == 'mode';
      }
      return const {'type', 'network', 'plugin', 'url', 'path'}.contains(field);
    });

// A plugin can change while the node's type, address and port stay the same.
// Bind option edits to the decoded branch without pinning unrelated fields.
bool _editsPlugin(Document changes) => changes.keys.any(
  (key) => const {
    'plugin-opts',
    'obfs-opts',
  }.contains(_optionName(pathOf(key).first)),
);

String? _pluginIdentity(Document row) {
  final plugin = decoderKey(row, 'plugin');
  final obfs = decoderKey(row, 'obfs-opts');
  if (plugin.ambiguous ||
      obfs.ambiguous ||
      decoderKey(row, 'plugin-opts').ambiguous) {
    return null;
  }
  final opts = row[obfs.key];
  if (opts != null && opts is! Map) return null;
  final mode = decoderKey(
    opts as Map? ?? const {},
    'mode',
    replaceUnderscores: false,
  );
  if (mode.ambiguous) return null;
  // Different key spellings could otherwise leave two competing values after
  // replay. Store only a digest, never credentials or the original block.
  return _fingerprint([
    plugin.key,
    row[plugin.key],
    obfs.key,
    mode.key,
    opts?[mode.key],
    for (final name in ['plugin-opts', 'obfs-opts', 'server', 'port'])
      [
        for (final k in row.keys)
          if (_optionName(k) == name) k,
      ]..sort(),
  ]);
}

bool changesEndpoint(Document changes, {Object? type}) =>
    _redirects(changes) || _changesTransport(changes, type);

bool _redirects(Document changes) => changes.keys.any(
  (key) => const {
    'server',
    'port',
    'listen',
  }.contains(_optionName(pathOf(key).first)),
);
// Use the same endpoint as the decoder, including compatible key casing.
// Keep the existing digest for unambiguous, canonically spelled endpoints.
String? _peerFingerprint(Document row) {
  final values = <dynamic>[];
  for (final name in ['server', 'port', 'listen']) {
    final field = decoderKey(row, name);
    if (field.ambiguous) return null;
    values.add(row[field.key]);
  }
  final selectors = _peerSelectors[row['type']];
  if (selectors != null) {
    // Older deltas have no evidence about alternate endpoints. Require fresh
    // confirmation even when a selector has disappeared since the edit.
    values.add(row['type']);
    if (row['type'] == 'http') {
      final headers = decoderKey(row, 'headers');
      if (headers.ambiguous) return null;
      final map = row[headers.key];
      if (map != null && map is! Map) return null;
      // HTTP field names are case-insensitive, but the core stores them in a
      // case-sensitive map. Do not let a second spelling introduce a second
      // credential when a local Basic password is replayed.
      values.add({
        if (map is Map)
          for (final entry in map.entries)
            if (entry.key.toString().toLowerCase() == 'proxy-authorization')
              entry.key: entry.value,
      });
    }
    for (final name in selectors) {
      final field = decoderKey(row, name);
      if (field.ambiguous) return null;
      values.add([field.key, row[field.key]]);
    }
  }
  return _fingerprint(values);
}

String _authFingerprint(Document row) => _fingerprint({
  for (final e in row.entries)
    if (privateOptionName(e.key) || _privateData(e.value)) e.key: e.value,
});

// Never store an unedited endpoint or any original credential in the delta.
Document _identity(Document before, Document changes) => {
  'type': before['type'],
  if (_editsPlugin(changes)) 'pluginIdentity': _pluginIdentity(before),
  if (_redirects(changes)) 'sourceAuth': _authFingerprint(before),
  if (_changesTransport(changes, before['type']))
    'sourceRow': _fingerprint(before),
  if (_hasSecrets(changes)) 'peer': _peerFingerprint(before),
};

bool _matchesIdentity(dynamic identity, Document row, Document changes) {
  if (identity is! Map) return row['type'] == null && !_hasSecrets(changes);
  if (identity['incompatible'] == true || identity['type'] != row['type']) {
    return false;
  }
  if (_editsPlugin(changes)) {
    final branch = _pluginIdentity(row);
    if (branch == null || identity['pluginIdentity'] != branch) return false;
  }
  if (_changesTransport(changes, row['type']) &&
      identity['sourceRow'] != _fingerprint(row)) {
    return false;
  }
  if (_redirects(changes) && identity['sourceAuth'] != _authFingerprint(row)) {
    return false;
  }
  if (!_hasSecrets(changes)) return true;
  final peer = _peerFingerprint(row);
  return peer != null && identity['peer'] == peer;
}

Document namedDelta(
  Map<String, Document> before,
  Document nodes, {
  Iterable<String> removed = const [],
}) => {
  'nodes': nodes,
  'version': 2,
  'identities': {
    for (final name in {...nodes.keys, ...removed})
      if (before[name] != null)
        name: _identity(
          before[name]!,
          Document.from(nodes[name] as Map? ?? {}),
        ),
  },
};

/// Build a new delta for the touched leaves without reinterpreting an old
/// explicit choice as inheritance when the source temporarily agrees with it.
/// Pins and resets use names so that a subsequent reorder cannot retarget them.
Document mergeNamedIntent({
  required String section,
  required Document inherited,
  required Document initial,
  required Document values,
  required Document previous,
  required Document fresh,
  required Set<String> resets,
  required Set<String> pins,
}) {
  Map<String, Document>? rows(Document doc) {
    final list = doc[section];
    return list is List ? _byName(list) : null;
  }

  final base = rows(inherited);
  final now = rows(values);
  final start = rows(initial);
  if (base == null ||
      now == null ||
      start == null ||
      fresh.isNotEmpty && fresh['nodes'] == null) {
    return fresh;
  }
  final nodes = Document.from(fresh['nodes'] as Map? ?? {});
  final identities = Document.from(fresh['identities'] as Map? ?? {});
  final oldIdentities = previous['identities'] as Map? ?? {};
  final suspended = <String>{};
  bool prefix(List<String> a, List<String> b) =>
      a.length <= b.length && deepConfigEquals(a, b.take(a.length).toList());
  final reset = resets.map(pathOf).where((p) => p.first == section).toList();
  for (final entry in (previous['nodes'] as Map? ?? {}).entries) {
    final name = entry.key as String;
    // Explicit deletion of a row supersedes all of its old choices.
    if (start.containsKey(name) && !now.containsKey(name)) continue;
    final touched = diffStructuralChanges(start[name] ?? {}, now[name] ?? {});
    final choices = Document.from(nodes[name] as Map? ?? {});
    final retained = <String, dynamic>{};
    for (final leaf in (entry.value as Map).entries) {
      final path = pathOf(leaf.key as String);
      if (reset.any((r) => prefix(r, [section, name, ...path])) ||
          touched.any((c) => prefix(c.path, path) || prefix(path, c.path))) {
        continue;
      }
      retained[leaf.key as String] = leaf.value;
      choices[leaf.key as String] = leaf.value;
    }
    if (choices.isEmpty) continue;
    nodes[name] = choices;
    if (retained.isNotEmpty &&
        (base[name] == null ||
            !_matchesIdentity(oldIdentities[name], base[name]!, retained))) {
      suspended.add(name);
      identities[name] = oldIdentities[name];
    } else if (base[name] != null) {
      identities[name] = _identity(base[name]!, choices);
    }
  }
  for (final pin in pins.map(pathOf).where((p) => p.first == section)) {
    final name = pin[1];
    if (!now.containsKey(name) || !base.containsKey(name)) continue;
    final path = pin.sublist(2);
    final choices = Document.from(nodes[name] as Map? ?? {});
    choices[jsonEncode(path)] = {'set': valueAt(now[name], path)};
    nodes[name] = choices;
    if (!suspended.contains(name)) {
      identities[name] = _identity(base[name]!, choices);
    }
  }
  // A missing upstream row does not revoke an explicit removal. Preserve
  // conflicting local additions until the user explicitly resets them.
  final removed = <String>{
    ...List<String>.from(fresh['removed'] as List? ?? []),
  };
  final added = Document.from(fresh['add'] as Map? ?? {});
  for (final name in List<String>.from(previous['removed'] as List? ?? [])) {
    if (reset.any((p) => p.length == 2 && p[1] == name) ||
        !start.containsKey(name) && now.containsKey(name)) {
      continue;
    }
    removed.add(name);
    if (oldIdentities.containsKey(name)) identities[name] = oldIdentities[name];
  }
  for (final e in (previous['add'] as Map? ?? {}).entries) {
    if (reset.any((p) => p.length == 2 && p[1] == e.key)) continue;
    if (base.containsKey(e.key)) added[e.key as String] = e.value;
  }
  final oldOrder = previous['order'] as List?;
  final preserveOrder =
      oldOrder != null &&
      deepConfigEquals(start.keys.toList(), now.keys.toList());
  if (nodes.isEmpty &&
      fresh.isEmpty &&
      removed.isEmpty &&
      added.isEmpty &&
      !preserveOrder) {
    return {};
  }
  return {
    ...fresh,
    'version': 2,
    'nodes': nodes,
    'identities': identities,
    if (removed.isNotEmpty) 'removed': removed.toList(),
    if (added.isNotEmpty) 'add': added,
    if (preserveOrder) 'order': oldOrder,
    if (previous['allowMissing'] == true) 'allowMissing': true,
    if (previous['owners'] != null) 'owners': previous['owners'],
  };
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

Document providerGuard(Document inherited, List<String> path) {
  final row = valueAt(inherited, path.take(2));
  return {
    'existingProvider': true,
    if (row is Map) ...{
      'providerType': row['type'],
      'providerOrigin': _fingerprint([row['url'], row['path']]),
      if (const {'type', 'url', 'path'}.contains(path[2]))
        'providerRow': _fingerprint(row),
    },
  };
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
    if (namedCollections.contains(path.last) &&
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
          ...namedDelta(before, nodes, removed: removed),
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
        ...providerGuard(inherited, path),
      if (change.type == StructuralChangeType.remove)
        'remove': true
      else
        'set': next,
      if (old is List &&
          (namedCollections.contains(path.last) ||
              path.first == 'rules' ||
              path.first == 'sub-rules'))
        'base': _fingerprint(old),
    };
  }
  return edits;
}

Document overlayEdits(
  Document base,
  Document edits, {
  Set<String>? conflicts,
  bool global = false,
  String? ownerScope,
}) {
  if (edits.isEmpty) return base;
  final changes = <StructuralChange>[];
  for (final entry in edits.entries) {
    final path = pathOf(entry.key);
    final edit = entry.value as Map;
    final old = valueAt(base, path);
    if (global && sensitiveOverride(entry.key, edit)) {
      final owners = edit['owners'];
      if (owners is! List || owners.isEmpty) {
        conflicts?.add(entry.key);
        continue;
      }
      if (ownerScope == null || !owners.contains(ownerScope)) continue;
    }
    if (edit['newProvider'] == true && old != null) {
      conflicts?.add(entry.key);
      continue;
    }
    if (edit['existingProvider'] == true) {
      final provider = valueAt(base, path.take(2));
      final guard = providerGuard(base, path);
      final transport = guard.containsKey('providerRow');
      if (provider is! Map ||
          edit.containsKey('providerType') &&
              edit['providerType'] != guard['providerType'] ||
          transport && edit['providerRow'] != guard['providerRow'] ||
          sensitiveOverride(entry.key, edit) &&
              edit['providerOrigin'] != guard['providerOrigin']) {
        conflicts?.add(entry.key);
        continue;
      }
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
      final identities = edit['identities'] as Map? ?? {};
      final bad = <(String, List<String>)>[];
      for (final node in nodes.entries) {
        final name = node.key as String;
        if (!index.containsKey(name)) {
          conflicts?.add(entry.key);
          continue;
        }
        final leaves = Document.from(node.value as Map);
        if (!_matchesIdentity(identities[name], index[name]!, leaves)) {
          for (final key in leaves.keys) {
            bad.add((name, pathOf(key)));
          }
          continue;
        }
        final nested = <String>{};
        index[name] = overlayEdits(index[name]!, leaves, conflicts: nested);
        for (final key in nested) {
          bad.add((name, pathOf(key)));
        }
      }
      for (final name in edit['removed'] as List? ?? []) {
        if (index[name] != null &&
            !_matchesIdentity(identities[name], index[name]!, {})) {
          conflicts?.add(entry.key);
          continue;
        }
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
      if (bad.isNotEmpty) {
        final positions = {
          for (final (i, n) in names.where(index.containsKey).indexed) n: i,
        };
        for (final (name, leaf) in bad) {
          final i = positions[name];
          conflicts?.add(
            i == null ? entry.key : jsonEncode([...path, '$i', ...leaf]),
          );
        }
      }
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

// Names are lookup keys only. Keep user-supplied identifiers out of review text.
List<String>? describeNamedChanges(
  List before,
  List after, {
  required String Function(int, List<String>) field,
  required String Function(String, String) t,
}) {
  final from = _byName(before), to = _byName(after);
  if (from == null || to == null) return null;
  final positions = {for (final (i, key) in from.keys.indexed) key: i};
  final rows = <String>[];
  for (final (i, key) in from.keys.indexed) {
    if (!to.containsKey(key)) rows.add('#${i + 1} ${t("移除", "Remove")}');
  }
  for (final (i, key) in to.keys.indexed) {
    final old = positions[key];
    if (old == null) {
      rows.add('#${i + 1} ${t("新增", "Add")}');
      continue;
    }
    final fields = diffStructuralChanges(
      from[key]!,
      to[key]!,
    ).map((ch) => field(i, ch.path));
    if (old == i && fields.isEmpty) continue;
    rows.add(
      [
        if (old != i) '#${old + 1} →',
        '#${i + 1}',
        if (fields.isNotEmpty) fields.join(', '),
      ].join(' '),
    );
  }
  return rows;
}
