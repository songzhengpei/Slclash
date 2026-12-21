import 'dart:convert';

import 'package:fl_clash/models/models.dart';

import 'runtime_config_patch.dart';
import 'runtime_edits.dart';
import 'structural_config_diff.dart';

const inheritedScalars = {
  'mode',
  'port',
  'socks-port',
  'redir-port',
  'tproxy-port',
  'mixed-port',
  'ipv6',
  'log-level',
  'tcp-concurrent',
  'unified-delay',
  'find-process-mode',
  'keep-alive-interval',
  'global-ua',
  'geodata-loader',
};
const _lockedStrings = {
  'external-ui',
  'external-ui-url',
  'external-controller-tls',
  'external-controller-pipe',
  'external-controller-unix',
  'interface-name',
};

bool platformField(List<String> path, [Document? base]) {
  if (path.isEmpty) return false;
  if (_lockedStrings.contains(path.first)) return true;
  if (path.length == 2) {
    if (path.first == 'tun') return slclashOwnedTunFields.contains(path.last);
    if (path.first == 'profile') return path.last == 'store-selected';
  }
  return path.length == 3 &&
      path.first.endsWith('-providers') &&
      path.last == 'path' &&
      valueAt(base, [path.first, path[1], 'type']) == 'http';
}

// Parent replacement in YAML must not bypass leaf-level ownership. For
// HTTP providers a changed URL is allowed, a hand-written cache path isn't.
bool changesManagedFields(Document before, Document after) {
  for (final key in _lockedStrings) {
    if (before.containsKey(key) != after.containsKey(key) ||
        !deepConfigEquals(before[key], after[key])) {
      return true;
    }
  }
  for (final (section, keys) in [
    ('tun', slclashOwnedTunFields),
    ('profile', {'store-selected'}),
  ]) {
    final a = before[section], b = after[section];
    for (final key in keys) {
      final had = a is Map && a.containsKey(key);
      final has = b is Map && b.containsKey(key);
      if (had != has || had && !deepConfigEquals(a[key], b[key])) return true;
    }
  }
  for (final section in ['proxy-providers', 'rule-providers']) {
    final rows = after[section];
    if (rows is! Map) continue;
    for (final e in rows.entries) {
      final row = e.value;
      if (row is! Map || row['type'] != 'http') continue;
      final previous = valueAt(before, [section, e.key.toString()]);
      if (row.containsKey('path') &&
          (previous is! Map || previous['path'] != row['path'])) {
        return true;
      }
    }
  }
  return false;
}

bool _specified(RuntimeInput input, Document base, String key) {
  final parts = input.parts;
  return parts == null ||
      parts.source.containsKey(key) ||
      (input.script && !deepConfigEquals(parts.normalized[key], base[key]));
}

// The historical preference file serialized every default. Its presence is
// not a signal that the user opted out of subscription inheritance.
PatchClashConfig inheritedPatch(
  RuntimeInput input,
  Document base,
  PatchClashConfig prefs,
) {
  final data = <String, dynamic>{
    for (final key in inheritedScalars)
      if (_specified(input, base, key)) key: base[key],
  };
  for (final key in [
    'mode',
    'log-level',
    'find-process-mode',
    'geodata-loader',
  ]) {
    if (data[key] is String) data[key] = (data[key] as String).toLowerCase();
  }
  if (data['geodata-loader'] == '') data.remove('geodata-loader');
  final geo = base['geox-url'];
  final rawGeo = input.parts?.source['geox-url'];
  final normalized = input.parts?.normalized['geox-url'];
  data['geox-url'] = {
    ...defaultGeoXUrl.toJson(),
    if (geo is Map)
      for (final key in slclashOwnedGeoXUrlFields)
        if (geo[key] is String &&
            (input.parts == null ||
                rawGeo is Map && rawGeo.containsKey(key) ||
                input.script &&
                    normalized is Map &&
                    normalized[key] != geo[key]))
          key: geo[key],
  };
  return PatchClashConfig.fromJson(
    data,
  ).copyWith(tun: prefs.tun, dns: prefs.dns);
}

PatchClashConfig projectPatch(Document document, PatchClashConfig prefs) {
  final hosts = document['hosts'];
  return PatchClashConfig.fromJson({
    for (final key in {
      ...inheritedScalars,
      'geox-url',
      'allow-lan',
      'external-controller',
    })
      key: document[key],
    'hosts': {
      if (hosts is Map)
        for (final e in hosts.entries)
          e.key.toString(): e.value is List
              ? (e.value as List).join(',')
              : e.value.toString(),
    },
  }).copyWith(tun: prefs.tun, dns: prefs.dns);
}

const _ports = ['port', 'socks-port', 'redir-port', 'tproxy-port'];

void resolveMixedPort(Document doc, {required bool automatic}) {
  final used = <int>{};
  for (final key in _ports) {
    final value = doc[key] ?? 0;
    if (value is! int ||
        value < 0 ||
        value > 65535 ||
        value > 0 && !used.add(value)) {
      throw FormatException('Invalid or duplicate port · $key');
    }
  }
  void reserve(String key, dynamic address) {
    if (address is! String || address.isEmpty) return;
    final port = int.tryParse(address.split(':').last);
    if (port != null && port > 0 && !used.add(port)) {
      throw FormatException('Invalid or duplicate port · $key');
    }
  }

  final dns = doc['dns'];
  if (dns is Map && dns['enable'] == true) reserve('dns.listen', dns['listen']);
  reserve('external-controller', doc['external-controller']);
  final listeners = doc['listeners'];
  if (listeners is List) {
    for (final item in listeners.whereType<Map>()) {
      final ports = item['port'];
      if (ports == null) continue;
      for (final range in ports.toString().split('/')) {
        final ends = range.split('-');
        final start = int.tryParse(ends.first);
        final end = int.tryParse(ends.last);
        if (start == null ||
            end == null ||
            start <= 0 ||
            end < start ||
            end > 65535) {
          continue;
        }
        for (var n = start; n <= end; n++) {
          used.add(n);
        }
      }
    }
  }
  final port = doc['mixed-port'];
  if (automatic || port == 0 || port == null) {
    var free = defaultMixedPort;
    while (used.contains(free) && free < 65536) {
      free++;
    }
    doc['mixed-port'] = free;
  }
  final resolved = doc['mixed-port'];
  if (resolved is! int ||
      resolved < 1 ||
      resolved > 65535 ||
      used.contains(resolved)) {
    throw const FormatException('Invalid or duplicate port · mixed-port');
  }
}

class RuntimeDocument {
  final RuntimeInput input;
  final Document inherited;
  final Document submitted;
  final Set<String> conflicts;
  final bool sourceDns;
  final bool automaticPort;
  const RuntimeDocument(
    this.input,
    this.inherited,
    this.submitted,
    this.conflicts,
    this.sourceDns,
    this.automaticPort,
  );

  Document forScope(String scope, Document store, {Set<String>? conflicts}) =>
      scope == globalScope
      ? inherited
      : overlayEdits(
          inherited,
          globalFor(store, input.scope),
          conflicts: conflicts,
          global: true,
          ownerScope: input.scope,
        );

  Document intent(Document store, {Set<String>? skipped}) {
    final base = forScope(input.scope, store, conflicts: skipped);
    return overlayEdits(base, editsIn(store, input.scope), conflicts: skipped);
  }

  Document resolve(Document store, {Set<String>? skipped}) {
    final result =
        deepCopyConfigValue(intent(store, skipped: skipped)) as Document;
    for (final key in _lockedStrings) {
      result[key] = '';
    }
    final controller = result['external-controller'];
    if (controller != '' &&
        controller != null &&
        controller != '127.0.0.1:9090') {
      throw const FormatException('Local controller only');
    }
    final profile = Document.from(result['profile'] as Map? ?? {});
    result['profile'] = profile..['store-selected'] = false;
    applyOwnedTunPatch(result, Document.from(inherited['tun'] as Map? ?? {}));
    final explicit = [
      globalScope,
      input.scope,
    ].any((s) => editsIn(store, s).containsKey(jsonEncode(['mixed-port'])));
    resolveMixedPort(result, automatic: automaticPort && !explicit);
    alignDnsIpv6WithCore(result, coreIpv6: result['ipv6'] == true);
    return result;
  }

  static RuntimeDocument compose(
    RuntimeInput input,
    Document inherited,
    Document original,
    bool sourceDns,
  ) {
    final conflicts = <String>{};
    final automatic =
        !_specified(input, original, 'mixed-port') ||
        (inherited['mixed-port'] ?? 0) == 0;
    resolveMixedPort(inherited, automatic: automatic);
    for (final key in _lockedStrings) {
      inherited[key] = '';
    }
    final draft = RuntimeDocument(
      input,
      inherited,
      {},
      conflicts,
      sourceDns,
      automatic,
    );
    return RuntimeDocument(
      input,
      inherited,
      draft.resolve(input.store, skipped: conflicts),
      conflicts,
      sourceDns,
      automatic,
    );
  }
}

// A DNS preset is a separate template. Switching back to subscription DNS
// must leave the preset intact, without turning it into a YAML override.
String dnsTemplateKey(String scope) => 'dns-template/$scope';

bool useDnsTemplate(Document store, String? scope, bool legacy) =>
    store[dnsTemplateKey(scope ?? globalScope)]?['override'] as bool? ??
    store[dnsTemplateKey(globalScope)]?['override'] as bool? ??
    legacy;

Dns dnsTemplate(Document store, String? scope, Dns original) {
  final value =
      store[dnsTemplateKey(scope ?? globalScope)]?['preset'] ??
      store[dnsTemplateKey(globalScope)]?['preset'];
  if (value is! Map) return original;
  return Dns.safeDnsFromJson(Document.from(value));
}
