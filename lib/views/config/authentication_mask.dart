import 'dart:convert';

import 'package:yaml/yaml.dart';

const _mask = '••••••';

String maskedAccount(String item) {
  final name = RegExp(r'^([^:\s]+):').firstMatch(item)?.group(1);
  return name == null ? _mask : '$name:$_mask';
}

YamlList? _accounts(YamlNode root) {
  if (root is! YamlMap) return null;
  final accounts = root.nodes['authentication'];
  if (accounts == null || accounts.value == null) return null;
  if (accounts is! YamlList || accounts.any((item) => item is! String)) {
    throw const FormatException();
  }
  return accounts;
}

// Bind each masked scalar to its exact YAML path and containing endpoint.
// A moved node must never acquire credentials from the previous occupant.
const proxyCredentialKeys = {
  'auth-key',
  'age-secret-key',
  'primary-key',
  'key',
  'seed',
  'tls-auth',
  'tls-crypt',
  'tls-crypt-v2',
  'header-protection-key',
  'userkey',
  'identity-secret',
  'network-secret',
  'local-private-key',
  'local-public-key',
  'authorization',
  'proxy-authorization',
  'cookie',
  'x-api-key',
  'api-key',
};

Map<String, YamlNode> _credentials(YamlNode root, {bool restoring = false}) {
  final found = <String, YamlNode>{};
  final seen = Set<YamlNode>.identity();
  final shared = Set<YamlNode>.identity();
  final protected = Set<YamlNode>.identity();

  void visit(
    YamlNode node,
    List<Object?> path,
    List<YamlNode> parents,
    bool hide,
  ) {
    if (node is YamlScalar) {
      if (hide && node.value != null && node.value != '') {
        found[jsonEncode(path)] = node;
        protected.addAll(parents);
      }
      return;
    }
    if (!seen.add(node)) {
      shared.add(node);
      return;
    }
    final ancestors = [...parents, node];
    if (node is YamlMap) {
      final identity = [
        for (final key in ['name', 'type', 'server', 'port', 'url', 'path'])
          if (node[key] is String || node[key] is num) [key, node[key]],
      ];
      for (final entry in node.nodes.entries) {
        final key = (entry.key as YamlNode).value.toString();
        visit(
          entry.value,
          [...path, identity, key],
          ancestors,
          hide || proxyCredentialKeys.contains(key.toLowerCase()),
        );
      }
    } else if (node is YamlList) {
      for (var i = 0; i < node.length; i++) {
        visit(node.nodes[i], [...path, i], ancestors, hide);
      }
    }
  }

  visit(root, [], [], false);
  if (restoring && shared.any(protected.contains)) {
    throw const FormatException();
  }
  return found;
}

String _substitute(String yaml, Map<YamlNode, String> replacements) {
  if (replacements.isEmpty) return yaml;
  final nodes = replacements.keys.toList()
    ..sort((a, b) => a.span.start.offset.compareTo(b.span.start.offset));
  final output = StringBuffer();
  var offset = 0;
  for (final node in nodes) {
    final span = node.span;
    if (span.start.offset < offset) throw const FormatException();
    output
      ..write(yaml.substring(offset, span.start.offset))
      ..write(jsonEncode(replacements[node]));
    if (span.text.endsWith('\n')) output.writeln();
    offset = span.end.offset;
  }
  output.write(yaml.substring(offset));
  return output.toString();
}

// Replace scalar spans only. Preserve source comments, layout and unrelated keys.
String maskAuthenticationYaml(String yaml) {
  final root = loadYamlNode(yaml);
  final accounts = _accounts(root);
  final replacements = Map<YamlNode, String>.identity();
  if (accounts != null) {
    for (final node in accounts.nodes) {
      replacements[node] = maskedAccount(node.value as String);
    }
  }
  for (final node in _credentials(root).values) {
    replacements[node] = _mask;
  }
  return _substitute(yaml, replacements);
}

// Aliases resolve to the same node instance, even across nested mappings.
// Check both list and scalar references before replacing any placeholder.
void _checkReferences(
  YamlNode root,
  YamlList? accounts,
  Iterable<YamlNode> secrets,
) {
  final protected = Set<YamlNode>.identity()..addAll(secrets);
  if (accounts != null) protected.addAll([accounts, ...accounts.nodes]);
  final seen = Set<YamlNode>.identity();
  final pending = [root];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    if (!seen.add(node)) {
      if (protected.contains(node)) throw const FormatException();
      continue;
    }
    if (node is YamlMap) {
      pending.addAll(node.nodes.keys.cast<YamlNode>());
      pending.addAll(node.nodes.values);
    } else if (node is YamlList) {
      pending.addAll(node.nodes);
    } else if (node.value is String &&
        (node.value as String).contains(_mask) &&
        !protected.contains(node)) {
      throw const FormatException();
    }
  }
}

String restoreAuthenticationYaml(String draft, String original) {
  final root = loadYamlNode(draft);
  final after = _accounts(root);
  final credentials = _credentials(root, restoring: true);
  _checkReferences(root, after, credentials.values);
  final replacements = Map<YamlNode, String>.identity();
  final source = loadYamlNode(original);
  final previous = _credentials(source, restoring: true);
  for (final entry in credentials.entries) {
    final node = entry.value;
    if (node.value != _mask) continue;
    final old = previous[entry.key];
    if (old == null) throw const FormatException();
    replacements[node] = old.value.toString();
  }
  final before = _accounts(source);
  if (after != null) {
    var end = after.span.end.offset;
    for (var i = after.length - 1; i >= 0; i--) {
      final node = after.nodes[i];
      if (node.span.start.offset < after.span.start.offset ||
          node.span.end.offset > end) {
        throw const FormatException();
      }
      end = node.span.start.offset;
      if (!(after[i] as String).contains(_mask)) continue;
      if (before == null ||
          i >= before.length ||
          after[i] != maskedAccount(before[i] as String)) {
        throw const FormatException();
      }
      replacements[node] = before[i] as String;
    }
  }
  draft = _substitute(draft, replacements);
  if (draft.contains(_mask)) throw const FormatException();
  return draft;
}
