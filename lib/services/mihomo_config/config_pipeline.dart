import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:path/path.dart' as p;
import 'config_overrides.dart';
import 'effective_config.dart';
import 'runtime_config_patch.dart';
import 'source_config.dart';
import 'structural_config_diff.dart';

/// RawConfig synthesizes zeroes, lists and entire maps. They must not
/// masquerade as authored settings, including on the pre-script base.
MihomoConfigMap profileBase(
  MihomoConfigMap source,
  MihomoConfigMap normalized,
) {
  final base = mergeSourceWithNormalized(source, normalized);
  for (final key in {...defaultClashConfig.toJson().keys, 'sniffer'}) {
    final original = source[key];
    if (original == null) {
      base.remove(key);
    } else if (original is Map) {
      // Preserve explicitly supplied DNS maps (including dotted domain
      // names), without inserting RawDNS defaults or dropping unknown keys.
      base[key] = toPlainDartStructure(original);
    } else if (base[key] == null) {
      base[key] = original;
    }
  }
  return base;
}

MihomoConfigMap _dnsDefaults(Dns dns) => dns.toJson()
  ..['nameserver-policy'] = {
    for (final entry in dns.nameserverPolicy.entries)
      entry.key: entry.value.splitByMultipleSeparators,
  }
  ..['fallback-filter'] = dns.fallbackFilter.toJson();

MihomoConfigMap _defaults(PatchClashConfig patch, String ua, bool automatic) {
  final dns = _dnsDefaults(patch.dns);
  dns['enable'] = true;
  dns['nameserver'] = {...patch.dns.nameserver, 'system://'}.toList();
  if (!automatic) {
    // Don't introduce fallback routing, policies or a network listener
    // into a working subscription that did not request them.
    for (final key in [
      'listen',
      'nameserver-policy',
      'fallback-filter',
      'fallback',
      'proxy-server-nameserver',
      'fake-ip-filter',
    ]) {
      dns.remove(key);
    }
  }
  return patch.toJson()
    ..['global-ua'] = patch.globalUa ?? ua
    ..['geox-url'] = patch.geoXUrl.toJson()
    ..['tun'] = patch.tun.toJson()
    ..['dns'] = dns
    ..['hosts'] = {
      for (final h in patch.hosts.entries)
        h.key: h.value.splitByMultipleSeparators,
    }
    ..['sniffer'] = {'enable': false}
    ..['rules'] = <String>[];
}

void _fill(Map target, Map defaults) {
  for (final entry in defaults.entries) {
    final old = target[entry.key];
    if (old == null) {
      target[entry.key] = toPlainDartStructure(entry.value);
    } else if (old is Map &&
        entry.value is Map &&
        entry.key != 'hosts' &&
        entry.key != 'nameserver-policy') {
      _fill(old, entry.value);
    }
  }
}

EffectiveConfig synthesizeEffectiveConfig({
  required MihomoConfigMap source,
  MihomoConfigMap normalized = const {},
  PatchClashConfig patch = defaultClashConfig,
  ConfigOverrides overrides = const ConfigOverrides.empty(),
  String? scopeKey,
  String defaultUA = 'SlClash',
  bool appendSystemDns = false,
  bool overrideDns = false,
  String providerDirectory = 'providers',
}) {
  final base = profileBase(source, normalized);
  final config = Map<String, dynamic>.of(base);
  final automatic = base['dns']?['enable'] != true;
  final defaults = _defaults(patch, defaultUA, automatic);
  final origins = <String, FieldSource>{};
  final constraints = <String, String>{};
  // Copy only the maps we mutate. Lists such as proxies can be very large.
  for (final key in {
    ...defaults.keys,
    'profile',
    'proxy-providers',
    'rule-providers',
  }) {
    if (config[key] is Map) config[key] = toPlainDartStructure(config[key]);
  }
  _fill(config, defaults);
  final dns = config['dns'] as Map;
  if (automatic) {
    dns['enable'] = true;
    origins['dns.enable'] = FieldSource.appDefault;
  }
  if ((dns['nameserver'] as List).isEmpty) {
    dns['nameserver'] = defaults['dns']['nameserver'];
    origins['dns.nameserver'] = FieldSource.appDefault;
  }

  void set(String key, dynamic value, FieldSource origin) {
    final path = key.split('.');
    Map parent = config;
    for (final part in path.take(path.length - 1)) {
      parent = parent[part] ??= <String, dynamic>{};
    }
    parent[path.last] = toPlainDartStructure(value);
    origins[key] = origin;
  }

  // Only the explicit legacy DNS switch opts into the old editor until M1.
  if (overrideDns && patch.dns != defaultDns) {
    final preset = _dnsDefaults(defaultDns);
    for (final entry in _dnsDefaults(patch.dns).entries) {
      final key = entry.key;
      if (key == 'fallback-filter') {
        for (final sub in (entry.value as Map).entries) {
          if (!deepConfigEquals(sub.value, preset[key][sub.key])) {
            set('dns.$key.${sub.key}', sub.value, FieldSource.profileOverride);
          }
        }
      } else if (!deepConfigEquals(entry.value, preset[key])) {
        set('dns.$key', entry.value, FieldSource.profileOverride);
      }
    }
  }
  for (final entry in overrides.global.entries) {
    set(entry.key, entry.value, FieldSource.globalOverride);
  }
  final local = overrides.profiles[scopeKey];
  if (local != null) {
    for (final entry in local.fields.entries) {
      set(entry.key, entry.value, FieldSource.profileOverride);
    }
    void merge(Map target, Map patch, String prefix) {
      for (final entry in patch.entries) {
        final key = entry.key;
        final path = '$prefix$key';
        if (entry.value is Map) {
          final child = target[key];
          final next = child is Map
              ? Map<String, dynamic>.of(child.cast<String, dynamic>())
              : <String, dynamic>{};
          target[key] = next;
          merge(next, entry.value, '$path.');
        } else {
          target[key] = entry.value;
          origins[path] = FieldSource.profileOverride;
        }
      }
    }

    final text = local.yamlPatch;
    if (text != null) merge(config, parseMihomoSourceConfig(text), '');
  }

  void lock(String key, dynamic value) {
    set(key, value, FieldSource.appDefault);
    constraints[key] = '由应用管理';
  }

  for (final key in ['external-ui', 'external-ui-url', 'interface-name']) {
    lock(key, '');
  }
  lock('profile.store-selected', false);
  for (final entry in patch.tun.toJson().entries) {
    lock('tun.${entry.key}', entry.value);
  }
  for (final entry in {
    'proxy-providers': 'proxies',
    'rule-providers': 'rules',
  }.entries) {
    for (final provider in (config[entry.key] as Map? ?? const {}).entries) {
      final item = provider.value as Map;
      final url = item['url'];
      if (item['type'] == 'http' && url is String) {
        item['path'] = p.join(providerDirectory, entry.value, url.toMd5());
        origins['${entry.key}.${provider.key}.path'] = FieldSource.appDefault;
      }
    }
  }
  final controller = config['external-controller'] as String;
  if (controller.isNotEmpty &&
      !RegExp(r'^127\.0\.0\.1:\d{1,5}$').hasMatch(controller)) {
    config['external-controller'] = '';
    constraints['external-controller'] = '仅允许本机访问控制端口';
  }

  final coreIpv6 = config['ipv6'] as bool;
  if (!coreIpv6 && config['dns']['ipv6'] == true) {
    constraints['dns.ipv6'] = '代理 IPv6 已关闭，当前暂不解析 IPv6';
  }
  alignDnsIpv6WithCore(config, coreIpv6: coreIpv6);
  if (appendSystemDns) {
    final servers = List<String>.from(config['dns']['nameserver'] as List);
    config['dns']['nameserver'] = [
      ...servers.where((s) => s != 'system://'),
      'system://',
    ];
  }
  final mixed = config['mixed-port'] as int;
  if (mixed == 0 ||
      (base['mixed-port'] == null &&
          origins['mixed-port'] == null &&
          mixed == defaultMixedPort)) {
    final port = _freePort(config);
    config['mixed-port'] = port;
    if (port != defaultMixedPort || mixed == 0) {
      constraints['mixed-port'] = '自动选择端口 $port';
    }
    if (origins['mixed-port'] == null) {
      origins['mixed-port'] = FieldSource.appDefault;
    }
  }
  final sniff = config['sniffer']?['sniff'];
  if (sniff is Map) {
    for (final item in sniff.values) {
      if (item['ports'] is List) {
        item['ports'] = [for (final port in item['ports']) '$port'];
      }
    }
  }
  return EffectiveConfig(
    resolved: config,
    yaml: yaml.encode(config),
    source: base,
    defaults: defaults,
    origins: origins,
    constraints: constraints,
    scopeKey: scopeKey,
  );
}

int _freePort(MihomoConfigMap config) {
  final occupied = <int>{};
  void reserve(dynamic address) {
    final port = int.tryParse('$address'.split(':').last);
    if (port != null) occupied.add(port);
  }

  for (final key in [
    'port',
    'socks-port',
    'redir-port',
    'tproxy-port',
    'external-controller',
    'external-controller-tls',
  ]) {
    reserve(config[key]);
  }
  reserve(config['dns']?['listen']);
  reserve(config['tuic-server']?['listen']);
  for (final listener in config['listeners'] as List? ?? const []) {
    reserve(listener['port']);
  }
  for (var port = defaultMixedPort; port <= 65535; port++) {
    if (!occupied.contains(port)) return port;
  }
  throw const FormatException('没有可用的代理端口');
}
