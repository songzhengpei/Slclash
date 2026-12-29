import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

const _header = '# slclash-home-v1 ';
const tailscaleDeviceTargets = ['100.64.0.0/10', 'fd7a:115c:a1e0::/48'];
const _private = [
  '10.0.0.0/8',
  '172.16.0.0/12',
  '192.168.0.0/16',
  ...tailscaleDeviceTargets,
];
final _label = RegExp(
  r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$',
  caseSensitive: false,
);
final _controlChars = RegExp(r'[\x00-\x1f\x7f]');
const _builtinProxies = {'DIRECT', 'REJECT', 'REJECT-DROP', 'PASS'};

bool _validDialerProxy(String value) =>
    value.length <= 256 &&
    !_controlChars.hasMatch(value) &&
    !value.trim().toLowerCase().startsWith('sl-home-');

String _normalizeDialerProxy(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return '';
  if (_builtinProxies.contains(value.toUpperCase())) return '';
  if (!_validDialerProxy(value)) return '';
  return value;
}

Map<String, String> _normalizeDialerProxies(Object? raw) {
  if (raw is! Map) return const {};
  final result = <String, String>{};
  for (final entry in raw.entries) {
    final key = entry.key is String ? (entry.key as String).trim() : '';
    final value = entry.value is String
        ? _normalizeDialerProxy(entry.value as String)
        : '';
    if (key.isNotEmpty && value.isNotEmpty) {
      result[key] = value;
    }
  }
  return result;
}

bool _inside(String address, String network) {
  final ip = InternetAddress.tryParse(address)?.rawAddress;
  final parts = network.split('/');
  final base = InternetAddress.tryParse(parts.first)?.rawAddress;
  if (ip == null || base == null || base.length != ip.length) return false;
  final bits = parts.length == 1 ? ip.length * 8 : int.tryParse(parts.last);
  if (bits == null || bits < 0 || bits > ip.length * 8) return false;
  for (int i = 0; i < bits; i++) {
    final mask = 128 >> (i % 8);
    if ((base[i ~/ 8] & mask) != (ip[i ~/ 8] & mask)) return false;
  }
  return true;
}

bool validHomeTarget(String target) {
  if (target.contains('%') || target.length > 253 || target != target.trim()) {
    return false;
  }
  final lower = target.toLowerCase();
  if (lower.endsWith('.ts.net')) {
    final parts = lower.split('.');
    return parts.length >= 4 && parts.every(_label.hasMatch);
  }
  final parts = target.split('/');
  if (parts.length > 2) return false;
  final address = InternetAddress.tryParse(parts.first);
  if (address == null) return false;
  final bytes = address.rawAddress;
  final bits = parts.length == 1 ? bytes.length * 8 : int.tryParse(parts.last);
  if (bits == null ||
      bits < 1 ||
      bits > bytes.length * 8 ||
      (parts.length > 1 && '$bits' != parts.last)) {
    return false;
  }
  for (int i = bits; i < bytes.length * 8; i++) {
    if ((bytes[i ~/ 8] & (128 >> (i % 8))) != 0) return false;
  }
  return _private.any(
    (net) =>
        bits >= int.parse(net.split('/').last) && _inside(parts.first, net),
  );
}

bool homeSubnet(String target) =>
    _private.take(3).any((net) => _inside(target.split('/').first, net));

bool isTailscaleIp(String ip) {
  if (ip.isEmpty || ip.contains('/') || !validHomeTarget(ip)) return false;
  if (InternetAddress.tryParse(ip) == null) return false;
  return tailscaleDeviceTargets.any((net) => _inside(ip, net));
}

bool validHomeProbe(String host, int port, List<String> targets) =>
    port > 0 &&
    port <= 65535 &&
    !host.contains('/') &&
    validHomeTarget(host) &&
    targets.any(
      (t) => t.toLowerCase() == host.toLowerCase() || _inside(host, t),
    );

typedef HomeWifi = ({String ssid, String gateway, int prefix});

HomeWifi? homeWifiFromJson(Object? value) {
  if (value
      case {
        'ssid': final String ssid,
        'gateway': final String gateway,
        'prefix': final int prefix,
      }
      when ssid.trim().isNotEmpty &&
          !gateway.contains('/') &&
          validHomeTarget(gateway) &&
          homeSubnet(gateway) &&
          prefix >= 8 &&
          prefix <= 30) {
    return (ssid: ssid, gateway: gateway, prefix: prefix);
  }
  return null;
}

class HomeSelfInfo {
  const HomeSelfInfo({
    required this.name,
    this.ips = const [],
    this.online = false,
  });

  final String name;
  final List<String> ips;
  final bool online;

  String? get primaryIp => ips.isEmpty ? null : ips.first;

  static HomeSelfInfo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'] is String ? (raw['name'] as String).trim() : '';
    final ips = (raw['ips'] is List ? raw['ips'] as List : const [])
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => !s.contains('/') && validHomeTarget(s))
        .toList();
    if (name.isEmpty && ips.isEmpty) return null;
    return HomeSelfInfo(
      name: name,
      ips: List.unmodifiable(ips),
      online: raw['online'] == true,
    );
  }
}

class HomePeerInfo {
  const HomePeerInfo({
    required this.id,
    required this.name,
    this.os = '',
    this.ips = const [],
    this.online = false,
    this.active = false,
    this.direct = false,
    this.relay = '',
    this.lastSeenMs = 0,
    this.routes = const [],
  });

  final String id;
  final String name;
  final String os;
  final List<String> ips;
  final bool online;
  final bool active;
  final bool direct;
  final String relay;
  final int lastSeenMs;
  final List<String> routes;

  String? get primaryIp => ips.isEmpty ? null : ips.first;

  static HomePeerInfo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'] is String ? (raw['id'] as String).trim() : '';
    final name = raw['name'] is String ? (raw['name'] as String).trim() : '';
    if (id.isEmpty && name.isEmpty) return null;
    final ips = (raw['ips'] is List ? raw['ips'] as List : const [])
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => !s.contains('/') && validHomeTarget(s))
        .toList();
    final routes = (raw['routes'] is List ? raw['routes'] as List : const [])
        .whereType<String>()
        .map((s) => s.trim())
        .where(validHomeTarget)
        .toList();
    final rawLastSeen = raw['lastSeenMs'] ?? raw['lastSeen'];
    final lastSeenMs = rawLastSeen is num && rawLastSeen > 0
        ? rawLastSeen.round()
        : 0;
    return HomePeerInfo(
      id: id.isNotEmpty ? id : name,
      name: name.isNotEmpty ? name : id,
      os: raw['os'] is String ? (raw['os'] as String).trim() : '',
      ips: List.unmodifiable(ips),
      online: raw['online'] == true,
      active: raw['active'] == true,
      direct: raw['direct'] == true,
      relay: raw['relay'] is String ? (raw['relay'] as String).trim() : '',
      lastSeenMs: lastSeenMs,
      routes: List.unmodifiable(routes),
    );
  }
}

class HomePingResult {
  const HomePingResult({
    required this.ok,
    this.path = '',
    this.via = '',
    this.latencyMs = 0,
    this.error = '',
  });

  const HomePingResult.failure(this.error)
    : ok = false,
      path = '',
      via = '',
      latencyMs = 0;

  factory HomePingResult.fromJson(Map<String, dynamic> m) {
    final rawLatency = m['latencyMs'];
    final latencyMs = rawLatency is num ? rawLatency.round() : 0;
    return HomePingResult(
      ok: m['ok'] == true,
      path: m['path'] is String ? (m['path'] as String).trim() : '',
      via: m['via'] is String ? (m['via'] as String).trim() : '',
      latencyMs: latencyMs < 0 ? 0 : latencyMs,
      error: m['error'] is String ? (m['error'] as String).trim() : '',
    );
  }

  final bool ok;
  final String path;
  final String via;
  final int latencyMs;
  final String error;
}

HomePingResult parseHomePingResult(String raw) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith('{')) {
    return HomePingResult.failure(trimmed.isEmpty ? 'unavailable' : trimmed);
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) {
      return HomePingResult.fromJson(decoded);
    }
    if (decoded is Map) {
      return HomePingResult.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (_) {
    // Fall through to invalid response failure.
  }
  return const HomePingResult.failure('invalid');
}

class HomeNetworkConfig {
  const HomeNetworkConfig({
    this.enabled = false,
    this.allowSubnets = true,
    this.allowDevices = false,
    this.homeWifi,
    this.hostname = 'SlClash',
    this.targets = const [],
    this.probeHost = '',
    this.probePort = 443,
    this.scopes = const [],
    this.dialerProxies = const {},
    this.allProfiles = false,
    this.autoTargets = true,
  });
  static const List<String> deviceTargets = tailscaleDeviceTargets;
  final bool enabled, allowSubnets, allowDevices, allProfiles, autoTargets;

  factory HomeNetworkConfig.forDevice(
    Map<String, dynamic>? saved,
    Iterable<String> available,
  ) {
    final config = saved == null
        ? const HomeNetworkConfig(allProfiles: true)
        : HomeNetworkConfig.fromJson(saved);
    return config.allProfiles
        ? config.copyWith(scopes: available.toList())
        : config;
  }

  List<String> get activeTargets {
    final base = allowSubnets
        ? List<String>.from(targets)
        : targets.where((s) => !homeSubnet(s)).toList();
    if (allowDevices) {
      for (final cidr in tailscaleDeviceTargets) {
        if (!base.contains(cidr)) base.add(cidr);
      }
    }
    return base;
  }

  List<String> get probeTargets =>
      allowDevices ? [...targets, ...tailscaleDeviceTargets] : targets;

  bool get probeEnabled =>
      probeHost.isNotEmpty && (allowSubnets || !homeSubnet(probeHost));
  final HomeWifi? homeWifi;
  final String hostname, probeHost;
  final List<String> targets, scopes;
  final Map<String, String> dialerProxies;
  final int probePort;

  String dialerProxyFor(String? scope) {
    if (scope == null || scope.isEmpty) return '';
    return dialerProxies[scope] ?? '';
  }

  HomeNetworkConfig withDialerProxy(String? scope, String? proxyName) {
    final key = scope?.trim() ?? '';
    if (key.isEmpty) return this;
    final normalized = _normalizeDialerProxy(proxyName);
    final next = Map<String, String>.from(dialerProxies);
    if (normalized.isEmpty) {
      next.remove(key);
    } else {
      next[key] = normalized;
    }
    return copyWith(dialerProxies: Map.unmodifiable(next));
  }

  HomeNetworkConfig copyWith({
    bool? enabled,
    bool? allowSubnets,
    bool? allowDevices,
    HomeWifi? homeWifi,
    bool clearWifi = false,
    String? hostname,
    List<String>? targets,
    String? probeHost,
    int? probePort,
    List<String>? scopes,
    Map<String, String>? dialerProxies,
    bool? allProfiles,
    bool? autoTargets,
  }) => HomeNetworkConfig(
    enabled: enabled ?? this.enabled,
    allowSubnets: allowSubnets ?? this.allowSubnets,
    allowDevices: allowDevices ?? this.allowDevices,
    homeWifi: clearWifi ? null : homeWifi ?? this.homeWifi,
    hostname: hostname ?? this.hostname,
    targets: targets ?? this.targets,
    probeHost: probeHost ?? this.probeHost,
    probePort: probePort ?? this.probePort,
    scopes: scopes ?? this.scopes,
    dialerProxies: dialerProxies ?? this.dialerProxies,
    allProfiles: allProfiles ?? this.allProfiles,
    autoTargets: autoTargets ?? this.autoTargets,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'allowSubnets': allowSubnets,
    'allowDevices': allowDevices,
    if (homeWifi case final wifi?)
      'homeWifi': {
        'ssid': wifi.ssid,
        'gateway': wifi.gateway,
        'prefix': wifi.prefix,
      },
    'hostname': hostname,
    'targets': targets,
    'probeHost': probeHost,
    'probePort': probePort,
    'scopes': scopes,
    'dialerProxies': _normalizeDialerProxies(dialerProxies),
    'allProfiles': allProfiles,
    'autoTargets': autoTargets,
  };

  factory HomeNetworkConfig.fromJson(Map<String, dynamic> m) =>
      HomeNetworkConfig(
        enabled: m['enabled'] as bool,
        allowSubnets: m['allowSubnets'] as bool? ?? true,
        allowDevices: m['allowDevices'] == true,
        homeWifi: homeWifiFromJson(m['homeWifi']),
        hostname: m['hostname'] as String,
        targets: List<String>.from(m['targets'] as List),
        probeHost: m['probeHost'] as String,
        probePort: m['probePort'] as int,
        scopes: List<String>.from(m['scopes'] as List),
        dialerProxies: _normalizeDialerProxies(m['dialerProxies']),
        allProfiles: m['allProfiles'] == true,
        autoTargets:
            m['autoTargets'] as bool? ?? (m['targets'] as List).isEmpty,
      );
}

String? homeNetworkValidation(HomeNetworkConfig config) {
  if (!_label.hasMatch(config.hostname)) return 'hostname';
  if (config.targets.length > 64 || !config.targets.every(validHomeTarget)) {
    return 'targets';
  }
  if (config.probeHost.isNotEmpty &&
      !validHomeProbe(config.probeHost, config.probePort, config.probeTargets)) {
    return 'probe';
  }
  if (!config.dialerProxies.values.every(_validDialerProxy)) {
    return 'dialerProxy';
  }
  if (config.enabled && config.scopes.isEmpty) return 'scopes';
  return null;
}

// Android application support = filesDir. Its no_backup sibling is outside
// both Android Auto Backup and the profile archives.
File homeSettingsFile(String home) =>
    File(p.join(p.dirname(home), 'no_backup', 'slclash-home', 'settings.json'));

Future<Map<String, dynamic>?> readHomeSettings(String home) async {
  final file = homeSettingsFile(home);
  if (!await file.exists()) return null;
  return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
}

// Only the final runtime document gets a binding. User YAML, scripts and
// previews are serialized from maps and cannot author this first-line comment.
String bindHomeNetwork(
  String yaml,
  String? scope,
  Map<String, dynamic>? saved,
) {
  if (saved == null ||
      scope == null ||
      saved['enabled'] != true ||
      (saved['allProfiles'] != true &&
          !(saved['scopes'] as List).contains(scope))) {
    return yaml;
  }
  final config = HomeNetworkConfig.fromJson(saved);
  final dialerProxy = config.dialerProxyFor(scope);
  final meta = jsonEncode({
    'revision': saved['revision'],
    'scope': scope,
    'targets': config.activeTargets,
    if (dialerProxy.isNotEmpty) 'dialerProxy': dialerProxy,
  });
  final encoded = base64Url.encode(utf8.encode(meta));
  return '$_header$encoded\n$yaml';
}

List<String> homeRouteAddresses(List<String> base, String? yaml) {
  if (base.isEmpty || yaml == null || !yaml.startsWith(_header)) return base;
  final encoded = yaml.substring(_header.length, yaml.indexOf('\n'));
  final meta = jsonDecode(utf8.decode(base64Url.decode(encoded))) as Map;
  final routes = base.toSet();
  for (final target in (meta['targets'] as List).cast<String>()) {
    final addr = target.split('/').first;
    final ip = InternetAddress.tryParse(addr);
    if (ip == null || !validHomeTarget(target)) continue;
    final v6 = ip.type == InternetAddressType.IPv6;
    // An empty family already gets a default route in AndroidTunPlan.
    if (!base.any((e) => e.contains(':') == v6)) continue;
    final prefix = target.contains('/')
        ? int.parse(target.split('/').last)
        : ip.rawAddress.length * 8;
    if (base.any(
      (r) => _inside(addr, r) && int.parse(r.split('/').last) <= prefix,
    )) {
      continue;
    }
    routes.add('$addr/$prefix');
  }
  return routes.toList();
}
