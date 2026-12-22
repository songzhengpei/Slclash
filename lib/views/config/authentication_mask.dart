import 'dart:convert';

import 'package:yaml/yaml.dart';

const _mask = '••••••';

String maskedAccount(String item) {
  final name = RegExp(r'^([^:\s]+):').firstMatch(item)?.group(1);
  return name == null ? _mask : '$name:$_mask';
}

YamlList? _accounts(String yaml) {
  final root = loadYamlNode(yaml);
  if (root is! YamlMap) return null;
  final accounts = root.nodes['authentication'];
  if (accounts == null || accounts.value == null) return null;
  if (accounts is! YamlList || accounts.any((item) => item is! String)) {
    throw const FormatException();
  }
  return accounts;
}

// Replace scalar spans only. Preserve source comments, layout and unrelated keys.
String maskAuthenticationYaml(String yaml) {
  final accounts = _accounts(yaml);
  if (accounts == null) return yaml;
  final nodes = (Set<YamlNode>.identity()..addAll(accounts.nodes)).toList()
    ..sort((a, b) => b.span.start.offset.compareTo(a.span.start.offset));
  for (final node in nodes) {
    yaml = _replace(yaml, node, maskedAccount(node.value as String));
  }
  return yaml;
}

String _replace(String yaml, YamlNode node, String value) {
  final span = node.span;
  final newline = span.text.endsWith('\n') ? '\n' : '';
  return yaml.replaceRange(span.start.offset, span.end.offset, jsonEncode(value) + newline);
}

// Only restore unchanged placeholders in their original account positions.
// Never copy a password into an arbitrary field, including via an alias.
String restoreAuthenticationYaml(String draft, String original) {
  if (!draft.contains(_mask)) return draft;
  final before = _accounts(original);
  final after = _accounts(draft);
  if (before == null || after == null) throw const FormatException();
  var end = after.span.end.offset;
  for (var i = after.length - 1; i >= 0; i--) {
    final node = after.nodes[i];
    if (node.span.start.offset < after.span.start.offset || node.span.end.offset > end) {
      throw const FormatException();
    }
    end = node.span.start.offset;
    if (!(after[i] as String).contains(_mask)) continue;
    if (i >= before.length || after[i] != maskedAccount(before[i] as String)) {
      throw const FormatException();
    }
    draft = _replace(draft, node, before[i] as String);
  }
  if (draft.contains(_mask)) throw const FormatException();
  return draft;
}
