import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:path/path.dart' as p;
import 'config_overrides.dart';
import 'effective_config.dart';
import 'runtime_config_patch.dart';
import 'source_config.dart';

String _pipelineText(String zh, String en) =>
    Intl.getCurrentLocale().startsWith('zh') ? zh : en;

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

const _autoDnsDefaultNameservers = ['223.5.5.5', '119.29.29.29'];
const _autoDnsNameservers = [
  'https://doh.pub/dns-query',
  'https://dns.alidns.com/dns-query',
];
const _autoDnsNameserverPolicy = <String, List<String>>{
  'geosite:cn': ['https://doh.pub/dns-query'],
};
const _autoFakeIpFilter = [
  '+.lan',
  '+.local',
  'time.*.com',
  'ntp.*.com',
  'connect.rom.miui.com',
  'connectivitycheck.gstatic.com',
  'captive.apple.com',
  'localhost.ptlogin2.qq.com',
];

MihomoConfigMap _dnsDefaults(Dns dns) => dns.toJson()
  ..['default-nameserver'] = List<String>.from(_autoDnsDefaultNameservers)
  ..['nameserver'] = List<String>.from(_autoDnsNameservers)
  ..['nameserver-policy'] = {
    for (final entry in _autoDnsNameserverPolicy.entries)
      entry.key: List<String>.from(entry.value),
  }
  ..['fake-ip-filter'] = List<String>.from(_autoFakeIpFilter)
  ..['fallback-filter'] = dns.fallbackFilter.toJson();

const _legacyDefaultGeoXUrls = <String, String>{
  'mmdb':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb',
  'geoip':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat',
  'geosite':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat',
  'asn':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/GeoLite2-ASN.mmdb',
};

Map<String, dynamic> _effectiveGeoXDefaults(GeoXUrl geoXUrl) {
  final defaults = defaultGeoXUrl.toJson();
  final current = geoXUrl.toJson();
  return {
    for (final entry in defaults.entries)
      entry.key: switch (current[entry.key]) {
        final String value
            when value.trim().isNotEmpty &&
                value.trim() != _legacyDefaultGeoXUrls[entry.key] =>
          value.trim(),
        _ => entry.value,
      },
  };
}

MihomoConfigMap _defaults(Tun tun, GeoXUrl geoXUrl, String ua, bool automatic) {
  // Only device TUN and GeoX URLs belong to the legacy patch. Never inherit
  // old desktop preferences or DNS credentials when a profile omits a field.
  const patch = defaultClashConfig;
  final dns = _dnsDefaults(patch.dns);
  dns['enable'] = true;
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
    ..['geox-url'] = _effectiveGeoXDefaults(geoXUrl)
    ..['tun'] = tun.toJson()
    ..['tcp-concurrent'] = true
    ..['unified-delay'] = true
    ..['log-level'] = 'warning'
    ..['find-process-mode'] = 'strict'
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
  String providerDirectory = 'providers',
}) {
  final base = profileBase(source, normalized);
  final config = Map<String, dynamic>.of(base);
  final rawBaseDns = base['dns'];
  if (rawBaseDns != null && rawBaseDns is! Map) {
    throw const FormatException('Invalid dns');
  }
  final supplied = rawBaseDns as Map?;
  final automatic = supplied?['enable'] != true;
  final defaults = _defaults(patch.tun, patch.geoXUrl, defaultUA, automatic);
  final origins = <String, FieldSource>{};
  final mergedMaps = <String>{};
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
  // Apply explicitly customized GeoX URLs from ResourcesView over source keys
  // while keeping empty, default, legacy-default, and unknown siblings untouched.
  final defaultGeoX = defaultGeoXUrl.toJson();
  final currentGeoX = patch.geoXUrl.toJson();
  for (final entry in currentGeoX.entries) {
    final raw = entry.value;
    final value = raw is String ? raw.trim() : '';
    if (value.isNotEmpty &&
        value != defaultGeoX[entry.key] &&
        value != _legacyDefaultGeoXUrls[entry.key]) {
      final geoX = config['geox-url'];
      if (geoX is Map) {
        geoX[entry.key] = value;
        origins['geox-url.${entry.key}'] = FieldSource.globalOverride;
      }
    }
  }
  // Only mark values that the mobile client actively supplies.
  for (final key in const [
    'ipv6',
    'tcp-concurrent',
    'unified-delay',
    'log-level',
  ]) {
    if (base[key] == null) origins[key] = FieldSource.appDefault;
  }
  final dns = config['dns'];
  if (dns is! Map) {
    throw const FormatException('Invalid dns');
  }
  if (automatic) {
    dns['enable'] = true;
    origins['dns.enable'] = FieldSource.appDefault;
    if (supplied?['default-nameserver'] == null) {
      origins['dns.default-nameserver'] = FieldSource.appDefault;
    }
    if (supplied?['fake-ip-filter'] == null) {
      origins['dns.fake-ip-filter'] = FieldSource.appDefault;
    }
  }
  if (supplied?['enhanced-mode'] == null) {
    origins['dns.enhanced-mode'] = FieldSource.appDefault;
  }
  final initialNameserver = dns['nameserver'];
  if (initialNameserver is! List ||
      initialNameserver.any((item) => item is! String)) {
    throw const FormatException('Invalid dns.nameserver');
  }
  if (supplied?['nameserver'] == null || initialNameserver.isEmpty) {
    dns['nameserver'] = defaults['dns']['nameserver'];
    origins['dns.nameserver'] = FieldSource.appDefault;
  }

  void set(String key, dynamic value, FieldSource origin) {
    final path = key.split('.');
    Map parent = config;
    for (final part in path.take(path.length - 1)) {
      final child = parent[part];
      if (child is Map) {
        parent = child;
      } else if (child == null) {
        parent = parent[part] = <String, dynamic>{};
      } else {
        throw FormatException('Invalid $part');
      }
    }
    parent[path.last] = toPlainDartStructure(value);
    origins[key] = origin;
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
          // A recursive edit marks this map, not its untouched children.
          mergedMaps.add(path);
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

  final effectiveDns = config['dns'];
  if (effectiveDns is! Map) {
    throw const FormatException('Invalid dns');
  }
  final effectiveNameserver = effectiveDns['nameserver'];
  if (effectiveNameserver is! List ||
      effectiveNameserver.any((item) => item is! String)) {
    throw const FormatException('Invalid dns.nameserver');
  }
  final configured = <String, dynamic>{
    'dns.ipv6': effectiveDns['ipv6'],
    'dns.nameserver': effectiveNameserver,
    for (final key in ['mixed-port', 'external-controller']) key: config[key],
  };
  void lock(String key, dynamic value) {
    set(key, value, FieldSource.appDefault);
    constraints[key] = _pipelineText('由应用管理', 'Managed by app');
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
    final rawProviders = config[entry.key];
    if (rawProviders == null) continue;
    if (rawProviders is! Map) {
      throw FormatException('Invalid ${entry.key}');
    }
    for (final provider in rawProviders.entries) {
      final item = provider.value;
      if (item is! Map) continue;
      final url = item['url'];
      if (item['type'] == 'http' && url is String) {
        item['path'] = p.join(providerDirectory, entry.value, url.toMd5());
        origins['${entry.key}.${provider.key}.path'] = FieldSource.appDefault;
      }
    }
  }
  final mode = config['mode'];
  if (mode is String) config['mode'] = mode.toLowerCase();
  if (!const {'rule', 'global', 'direct'}.contains(config['mode']) ||
      config['rules'] is! List || (config['rules'] as List).any((item) => item is! String)) {
    throw const FormatException('Invalid mode or rules');
  }
  final accounts = config['authentication'];
  if (accounts != null &&
      (accounts is! List || accounts.any((item) => item is! String))) {
    throw const FormatException('Invalid authentication');
  }
  final controller = config['external-controller'];
  if (controller is! String) {
    throw const FormatException('Invalid external-controller');
  }
  if (controller.isNotEmpty && !isControllerAddress(controller)) {
    config['external-controller'] = '';
    constraints['external-controller'] = _pipelineText(
      '仅允许本机访问控制端口',
      'External controller is restricted to loopback',
    );
  }

  final coreIpv6 = config['ipv6'];
  if (coreIpv6 is! bool) throw const FormatException('Invalid ipv6');
  if (!coreIpv6 && config['dns']['ipv6'] == true) {
    constraints['dns.ipv6'] = _pipelineText(
      '代理 IPv6 已关闭，当前暂不解析 IPv6',
      'Proxy IPv6 is disabled; IPv6 DNS resolution is suppressed',
    );
  }
  alignDnsIpv6WithCore(config, coreIpv6: coreIpv6);
  if (appendSystemDns) {
    final targetDns = config['dns'] as Map;
    final servers = List<String>.from(targetDns['nameserver'] as List);
    targetDns['nameserver'] = [
      ...servers.where((s) => s != 'system://'),
      'system://',
    ];
  }
  final mixed = config['mixed-port'];
  if (mixed is! int || mixed < 0 || mixed > 65535) {
    throw const FormatException('Invalid mixed-port');
  }
  if (mixed == 0 ||
      (base['mixed-port'] == null &&
          origins['mixed-port'] == null &&
          mixed == defaultMixedPort)) {
    final port = _freePort(config);
    config['mixed-port'] = port;
    if (port != defaultMixedPort || mixed == 0) {
      constraints['mixed-port'] = _pipelineText(
        '自动选择端口 $port',
        'Auto-selected port $port',
      );
    }
    if (origins['mixed-port'] == null) {
      // A missing port follows automatic allocation just like an explicit
      // zero. Expose the chosen port separately from that editing intent.
      configured['mixed-port'] = 0;
      origins['mixed-port'] = FieldSource.appDefault;
    }
  }
  final sniffer = config['sniffer'];
  if (sniffer != null && sniffer is! Map) {
    throw const FormatException('Invalid sniffer');
  }
  final sniff = (sniffer as Map?)?['sniff'];
  if (sniff is Map) {
    for (final item in sniff.values) {
      if (item is Map && item['ports'] is List) {
        item['ports'] = [for (final port in item['ports']) '$port'];
      }
    }
  }
  return EffectiveConfig(
    resolved: config,
    configured: configured,
    yaml: yaml.encode(config),
    source: base,
    defaults: defaults,
    origins: origins,
    mergedMaps: mergedMaps,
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
  final dns = config['dns'];
  if (dns is Map) {
    reserve(dns['listen']);
  }
  final tuicServer = config['tuic-server'];
  if (tuicServer is Map) {
    reserve(tuicServer['listen']);
  }
  final listeners = config['listeners'];
  if (listeners is List) {
    for (final listener in listeners) {
      if (listener is Map) {
        reserve(listener['port']);
      }
    }
  }
  for (var port = defaultMixedPort; port <= 65535; port++) {
    if (!occupied.contains(port)) return port;
  }
  throw FormatException(
    _pipelineText('没有可用的代理端口', 'No available proxy port'),
  );
}
