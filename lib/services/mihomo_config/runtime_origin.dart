import 'dart:convert';

import 'runtime_config_patch.dart';
import 'runtime_document.dart';
import 'runtime_edits.dart';
import 'runtime_evidence.dart';
import 'structural_config_diff.dart';

enum FieldOrigin {
  unknown,
  unset,
  supplied,
  normalized,
  core,
  script,
  app,
  automaticPort,
  safety,
  dnsPreset,
  dnsFallback,
  local,
  global,
  managed,
  conflict,
}

bool _owns(Map edits, List<String> path, Document values) {
  for (var i = path.length; i > 0; i--) {
    final edit = edits[jsonEncode(path.take(i).toList())];
    if (edit is! Map) continue;
    if (i == path.length || edit['nodes'] is! Map) return true;
    final name = valueAt(values, [...path.take(i + 1), 'name']);
    if (name is! String) return false;
    if (edit['add']?[name] != null) return true;
    final node = edit['nodes'][name];
    if (node is! Map) return false;
    return path.length == i + 1 || _owns(node, path.sublist(i + 1), values);
  }
  return false;
}

FieldOrigin fieldOrigin(
  RuntimeDocument doc,
  Document values,
  List<String> path,
) {
  final input = doc.input;
  if (platformField(path, values)) return FieldOrigin.managed;
  if (doc.conflicts.contains(jsonEncode(path))) return FieldOrigin.conflict;
  for (final scope in [input.scope, globalScope]) {
    final edits = scope == globalScope
        ? globalFor(input.store, input.scope)
        : editsIn(input.store, scope);
    if (_owns(edits, path, values)) {
      return scope == globalScope ? FieldOrigin.global : FieldOrigin.local;
    }
  }
  if (path.length == 1) {
    if ({'allow-lan', 'external-controller'}.contains(path.first)) {
      return FieldOrigin.safety;
    }
    if (path.first == 'mixed-port' && doc.automaticPort) {
      return FieldOrigin.automaticPort;
    }
  }
  if (path.length >= 2 &&
      path.first == 'dns' &&
      slclashOwnedDnsFields.contains(path[1]) &&
      (path[1] != 'fallback-filter' ||
          path.length < 3 ||
          slclashOwnedFallbackFilterFields.contains(path[2]))) {
    if (!doc.sourceDns) return FieldOrigin.dnsFallback;
    if (input.template) return FieldOrigin.dnsPreset;
  }
  final parts = input.parts;
  final inherited = correspondingPath(values, doc.inherited, path);
  if (inherited == null || !containsPath(doc.inherited, inherited)) {
    return FieldOrigin.unset;
  }
  if (parts == null) return FieldOrigin.unknown;
  final raw = correspondingPath(values, parts.source, path);
  final normal = correspondingPath(values, parts.normalized, path);
  final present = raw != null && containsPath(parts.source, raw);
  final normalized = normal != null && containsPath(parts.normalized, normal);
  final result = valueAt(doc.inherited, inherited);
  final rawValue = raw == null ? null : valueAt(parts.source, raw);
  final normalizedValue = normal == null
      ? null
      : valueAt(parts.normalized, normal);
  final script = input.scriptResult;
  if (script != null) {
    final scriptPath = correspondingPath(values, script, path);
    if (scriptPath != null && containsPath(script, scriptPath)) {
      final value = valueAt(script, scriptPath);
      if (!deepConfigEquals(value, result)) return FieldOrigin.app;
      if (!deepConfigEquals(value, normalized ? normalizedValue : rawValue) ||
          (!normalized && !present)) {
        return FieldOrigin.script;
      }
    }
  }
  if (present && deepConfigEquals(rawValue, result)) {
    return FieldOrigin.supplied;
  }
  if (!present &&
      (path.length == 1 && inheritedScalars.contains(path.first) ||
          path.first == 'geox-url' &&
              slclashOwnedGeoXUrlFields.contains(path.last))) {
    return FieldOrigin.app;
  }
  if (normalized && deepConfigEquals(normalizedValue, result)) {
    return present ? FieldOrigin.normalized : FieldOrigin.core;
  }
  return FieldOrigin.app;
}

/// Keep large positional lists atomic, as in the override store. The user
/// can drill into each list without inflating thousands of rules up front.
Iterable<List<String>> auditPaths(
  Iterable<Document> roots, [
  List<String> path = const [],
]) sync* {
  final keys = <String>{for (final root in roots) ...root.keys};
  for (final key in keys) {
    final next = [...path, key];
    final maps = [
      for (final root in roots)
        if (root[key] is Map) Document.from(root[key] as Map),
    ];
    if (maps.any((map) => map.isNotEmpty)) {
      yield* auditPaths(maps, next);
    } else {
      yield next;
    }
  }
}
