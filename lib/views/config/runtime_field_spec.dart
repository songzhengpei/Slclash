import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/services/mihomo_config/decoder_key.dart';
import 'package:fl_clash/services/mihomo_config/runtime_accounts.dart';
import 'package:fl_clash/services/mihomo_config/runtime_packets.dart';
import 'package:fl_clash/services/mihomo_config/runtime_provider_selection.dart';

import 'package:fl_clash/services/mihomo_config/runtime_decoder_seeds.dart';

import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_tuic.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';

part 'runtime_rule_tree.dart';
part 'runtime_protocol_model.dart';
part 'runtime_plugin_spec.dart';
part 'runtime_transport_validation.dart';
part 'runtime_datagram_spec.dart';
part 'runtime_packet_spec.dart';
part 'runtime_datagram_validation.dart';
part 'runtime_account_spec.dart';
part 'runtime_account_validation.dart';

const _policies = {
  'dns/nameserver-policy',
  'dns/proxy-server-nameserver-policy',
};
const _sniffers = ['HTTP', 'TLS', 'QUIC'];
const _ipVersions = ['dual', 'ipv4', 'ipv6', 'ipv4-prefer', 'ipv6-prefer'];
const _stacks = ['gvisor', 'system', 'mixed', 'mips'];
const _providers = ['file', 'http', 'inline'];

const _choices = {
  'proxies/*/transport': ['TCP', 'UDP'],
  'listeners/*/transport': ['TCP', 'UDP'],
  'proxies/*/ip-stack/mode': ['auto', 'gvisor', 'mips'],
  'proxies/*/ip-stack/congestion-controller': ['cubic', 'reno', 'bbr', 'bbr3'],
  'mode': ['rule', 'global', 'direct'],
  'log-level': ['silent', 'error', 'warning', 'info', 'debug'],
  'geodata-loader': ['memconservative', 'standard'],
  'find-process-mode': ['strict', 'always', 'off'],
  'dns/enhanced-mode': ['fake-ip', 'redir-host', 'normal'],
  'dns/fake-ip-filter-mode': ['blacklist', 'whitelist', 'rule'],
  'dns/cache-algorithm': ['lru', 'arc'],
  'external-controller': ['', '127.0.0.1:9090'],
  'tun/stack': _stacks,
  'listeners/*/stack': _stacks,
  'listeners/*/network/*': ['tcp', 'udp'],
  'tunnels/*/network/*': ['tcp', 'udp'],
  'proxy-providers/*/type': _providers,
  'rule-providers/*/type': _providers,
  'rule-providers/*/behavior': ['domain', 'ipcidr', 'classical'],
  'rule-providers/*/format': ['yaml', 'text', 'mrs'],
  'proxy-groups/*/hash-key': ['', 'in-user'],
  'proxy-groups/*/strategy': [
    'consistent-hashing',
    'round-robin',
    'sticky-sessions',
  ],
  'proxies/*/ip-version': _ipVersions,
  'proxy-providers/*/override/ip-version': _ipVersions,
  'proxies/*/smux/protocol': ['smux', 'yamux', 'h2mux'],
  'sniffer/sniffing/*': _sniffers,
};

// Fixed units only. Preserve Go duration strings and protocol-specific
// ranges as strings unless a decoder or its consumer defines a scalar unit.
const runtimeTimeUnits = {
  'listeners/*/tlsmirror-config/defer-instance-derived-write-time/base-nanoseconds':
      'ns',
  'listeners/*/tlsmirror-config/defer-instance-derived-write-time/uniform-random-multiplier-nanoseconds':
      'ns',
  'proxies/*/tlsmirror-opts/defer-instance-derived-write-time/base-nanoseconds':
      'ns',
  'proxies/*/tlsmirror-opts/defer-instance-derived-write-time/uniform-random-multiplier-nanoseconds':
      'ns',
  'proxies/*/tlsmirror-opts/embedded-traffic-generator/steps/*/wait-time/base-nanoseconds':
      'ns',
  'proxies/*/tlsmirror-opts/embedded-traffic-generator/steps/*/wait-time/uniform-random-multiplier-nanoseconds':
      'ns',
  'keep-alive-interval': 's',
  'keep-alive-idle': 's',
  'geo-update-interval': 'h',
  'ntp/interval': 'min',
  'dns/ipv6-timeout': 'ms',
  'dns/fake-ip-ttl': 's',
  'tun/udp-timeout': 's',
  'tun/icmp-timeout': 's',
  'tuic-server/max-idle-time': 'ms',
  'tuic-server/authentication-timeout': 'ms',
  'proxy-groups/*/interval': 's',
  'proxy-groups/*/timeout': 'ms',
  'proxy-groups/*/tolerance': 'ms',
  'proxy-providers/*/interval': 's',
  'proxy-providers/*/health-check/interval': 's',
  'proxy-providers/*/health-check/timeout': 'ms',
  'rule-providers/*/interval': 's',
  'listeners/*/handshake-timeout': 's',
  'listeners/*/tcp-idle-timeout': 's',
  'listeners/*/udp-timeout': 's',
  'listeners/*/icmp-timeout': 's',
  'listeners/*/max-idle-time': 'ms',
  'listeners/*/authentication-timeout': 'ms',
  'listeners/*/reality-config/max-time-difference': 'µs',
  'proxies/*/handshake-timeout': 's',
  'proxies/*/idle-session-check-interval': 's',
  'proxies/*/idle-session-timeout': 's',
  'proxies/*/heartbeat-interval': 'ms',
  'proxies/*/keep-alive-interval': 'ms',
  'proxies/*/request-timeout': 'ms',
  'proxies/*/hop-interval': 's',
  'proxies/*/persistent-keepalive': 's',
  'proxies/*/refresh-server-ip-interval': 's',
  'proxies/*/grpc-opts/ping-interval': 's',
  'proxies/*/ping': 's',
  'proxies/*/plugin-opts/keepalive': 's',
  'proxies/*/plugin-opts/autoexpire': 's',
  'proxies/*/plugin-opts/scavengettl': 's',
  'proxies/*/plugin-opts/interval': 'ms',
  'listeners/*/kcp-tun/keepalive': 's',
  'listeners/*/kcp-tun/autoexpire': 's',
  'listeners/*/kcp-tun/scavengettl': 's',
  'listeners/*/kcp-tun/interval': 'ms',
  'proxies/*/mekya-opts/max-write-delay': 'ms',
  'proxies/*/mekya-opts/max-write-duration-ms': 'ms',
  'proxies/*/mekya-opts/polling-interval-initial': 'ms',
  'listeners/*/mekya-config/max-write-delay': 'ms',
  'listeners/*/mekya-config/max-write-duration-ms': 'ms',
  'listeners/*/mekya-config/polling-interval-initial': 'ms',
  'proxies/*/xhttp-opts/reuse-settings/h-keep-alive-period': 's',
  'proxies/*/xhttp-opts/download-settings/reuse-settings/h-keep-alive-period':
      's',
};

/// Match each key as one segment. Provider names, header keys and policy names
/// may contain dots or slashes. An inline payload uses the outbound decoder.
String runtimePattern(Iterable<String> path) {
  var pattern = '';
  for (final key in path) {
    final dynamicKey =
        !runtimeSchema.containsKey(pattern) &&
        (runtimeItemTypes.containsKey(pattern) ||
            _policies.any((p) => pattern == '$p/*') ||
            pattern == 'hosts/*');
    if (!dynamicKey && (key.contains('/') || key == '*')) return '?';
    pattern = [
      if (pattern.isNotEmpty) pattern,
      dynamicKey ? '*' : key,
    ].join('/');
    if (pattern == 'proxy-providers/*/payload/*') pattern = 'proxies/*';
  }
  return pattern;
}

dynamic _owner(Document root, List<String> path, String key) => valueAt(root, [
  ...path.take(
    path.firstOrNull == 'proxy-providers' &&
            path.length >= 4 &&
            path[2] == 'payload'
        ? 4
        : 2,
  ),
  key,
]);

Map<String, String> runtimeFieldsFor(Document root, List<String> path) {
  final template = runtimePattern(path);
  final variants = runtimeProtocolFields[template];
  if (variants != null) {
    final protocol = _owner(
      root,
      path,
      template.endsWith('/plugin-opts') ? 'plugin' : 'type',
    );
    if (variants[protocol] case final fields?) return fields;
    if (variants.values.first.containsKey('type')) {
      return const {'type': 'string', 'name': 'string'};
    }
  }
  return runtimeSchema[template] ?? const {};
}

class RuntimeFieldSpec {
  RuntimeFieldSpec(this.root, this.path)
    : pattern = runtimePattern(path),
      parent = runtimePattern(path.take(path.length - 1));
  final Document root;
  final List<String> path;
  final String pattern;
  final String parent;

  /// Describe decoding separately from the submitted value. Explicit null,
  /// false, empty and zero must not be replaced with a constructor seed.
  String? decoderNote(String Function(String, String) t) {
    if (_accountNote(t) case final note?) return note;
    if (_packetNote(t) case final note?) return note;
    if (_datagramNote(t) case final note?) return note;
    if (path.length < 3 || !decoder) return null;
    final type = _owner(root, path, 'type');
    if (type is! String) return null;
    if (type == 'snell' && pattern == 'proxies/*/version') {
      return t(
        '默认版本 1。版本 5 按 4 运行，版本 6 的密钥需 12–255 字节。',
        'Defaults to v1. v5 runs as v4. v6 requires a 12–255 byte key.',
      );
    }
    if (type == 'masque' && pattern == 'proxies/*/name-cert-verify') {
      return t(
        '当前 MASQUE 将此项保留为占位字段，不校验证书名称。',
        'MASQUE keeps this placeholder and does not check certificate names.',
      );
    }
    if (type == 'openvpn' && pattern == 'proxies/*/udp') {
      return t(
        '当前 OpenVPN 固定支持 UDP，修改此项不会关闭 UDP。',
        'This OpenVPN adapter always enables UDP support.',
      );
    }
    if (type == 'vless' && pattern.startsWith('proxies/*/ws-headers')) {
      return t(
        '当前 VLESS 使用 ws-opts.headers，未发现此旧字段被读取。',
        'VLESS reads ws-opts.headers. This legacy field has no verified consumer.',
      );
    }
    if (parent != 'listeners/*' && parent != 'proxy-groups/*') return null;
    final container = valueAt(root, path.take(path.length - 1));
    if (container is! Map) return null;
    final initial = runtimeDecoderSeeds['${path.first}/$type/${path.last}'];
    if (initial == null) return null;
    final match = decoderKey(
      container,
      path.last,
      replaceUnderscores: parent == 'listeners/*',
    );
    if (match.ambiguous) {
      return t('存在多个兼容键名，取值未核实。', 'Multiple aliases. Value unverified.');
    }
    if (match.key != null && match.key != path.last) {
      return t(
        '已使用兼容键名，请核对原字段。',
        'An alias is present. Check the original field.',
      );
    }
    final limit = type == 'tuic' && path.last == 'max-udp-relay-packet-size'
        ? t(
            '含协议开销最多 1400 字节。',
            'At most 1400 bytes including protocol overhead.',
          )
        : null;
    if (match.key != null) return limit;
    final label = switch (initial) {
      true => t('开启', 'On'),
      false => t('关闭', 'Off'),
      List() => initial.join(', '),
      num() when unit != null => '$initial $unit',
      _ => initial.toString(),
    };
    return [
      t('内核解码初值 · $label', 'Initial decoder value when omitted · $label'),
      ?limit,
    ].join('\n');
  }

  String? get schema {
    if (packetFlag) return 'bool';
    if (packetVersion) return 'int';
    if (packetEncoding || packetRelay) return 'string';
    if (parent == 'listeners/*/users') {
      return valueAt(root, path.take(path.length - 1)) is Map
          ? 'string'
          : 'map';
    }
    if (parent == 'proxies/*/peers') {
      return _owner(root, path, 'type') == 'wireguard' ? 'map' : 'string';
    }
    if (parent == 'hosts/*' || _policies.any((p) => parent == '$p/*')) {
      return 'string';
    }
    return runtimeFieldsFor(
          root,
          path.sublist(0, path.length - 1),
        )[path.last] ??
        runtimeItemTypes[parent];
  }

  bool get multiple => _policies.contains(parent) || parent == 'hosts';
  dynamic get behavior => pattern == 'rule-providers/*/payload/*'
      ? _owner(root, path, 'behavior')
      : null;
  bool get classical => behavior == 'classical';
  bool get fakeIpRule =>
      pattern == 'dns/fake-ip-filter/*' &&
      valueAt(root, ['dns', 'fake-ip-filter-mode']) == 'rule';
  bool get decoder => {
    'proxies',
    'listeners',
    'proxy-groups',
    'proxy-providers',
    'rule-providers',
  }.contains(path.first);
  bool get rule =>
      pattern == 'rules/*' ||
      pattern == 'sub-rules/*/*' ||
      classical ||
      fakeIpRule;
  Iterable<String> get ruleTypes => fakeIpRule
      ? runtimeRuleTypes.where(
          (v) =>
              v.startsWith('DOMAIN') ||
              {'GEOSITE', 'RULE-SET', 'MATCH'}.contains(v),
        )
      : classical
      ? runtimeRuleTypes.where(
          (v) => !{'MATCH', 'RULE-SET', 'SUB-RULE'}.contains(v),
        )
      : runtimeRuleTypes;
  Iterable<String> get conditionTypes =>
      runtimeRuleTypes.where((v) => v != 'SUB-RULE' && v != 'MATCH');
  bool get resolver => {
    'dns/nameserver/*',
    'dns/default-nameserver/*',
    'dns/direct-nameserver/*',
    'dns/proxy-server-nameserver/*',
    'dns/fallback/*',
    'proxies/*/dns/*',
    for (final policy in _policies) ...['$policy/*', '$policy/*/*'],
  }.contains(pattern);
  bool get named =>
      {'proxies/*', 'proxy-groups/*', 'listeners/*'}.contains(pattern);
  bool get provider =>
      {'proxy-providers/*', 'rule-providers/*'}.contains(pattern);
  bool get port => {
    'mixed-port',
    'port',
    'socks-port',
    'redir-port',
    'tproxy-port',
    'ntp/port',
    'proxies/*/port',
    'proxies/*/peers/*/port',
    'proxies/*/primary-port',
    'proxies/*/secondary-port',
    'proxies/*/xhttp-opts/download-settings/port',
    for (final section in ['tun', 'listeners/*']) ...[
      '$section/exclude-src-port/*',
      '$section/exclude-dst-port/*',
    ],
  }.contains(pattern);
  bool get tunRange => {
    for (final section in ['tun', 'listeners/*']) ...[
      '$section/exclude-src-port-range/*',
      '$section/exclude-dst-port-range/*',
    ],
  }.contains(pattern);
  bool get range =>
      tunRange ||
      {
        'listeners/*/port',
        'sniffer/sniff/*/ports/*',
        'sniffer/port-whitelist/*',
        'proxies/*/port-range',
        'proxies/*/ports',
      }.contains(pattern);
  bool get endpoint => {
    'dns/listen',
    'tuic-server/listen',
    'listeners/*/target',
    'tunnels/*/address',
    'tunnels/*/target',
  }.contains(pattern);
  String? get unit => runtimeTimeUnits[pattern];
  String? get rangeHint {
    if (tunRange) return '8000:8100';
    if (pattern == 'proxies/*/port-range') return '8000-8100';
    if (pattern == 'proxies/*/ports') return '80,443,8000-8100';
    if (pattern.startsWith('sniffer/')) return '8000-8100';
    return range ? '80/443/8000-8100' : null;
  }

  List<String>? get choices {
    if (accountChoices case final options?) return options;
    if (packetRelay) return const ['native', 'quic'];
    if (packetVersion) return const ['0', '1', '2'];
    if (packetEncoding) return const ['', 'xudp', 'packetaddr', 'packet'];
    if (_datagramOptions case final options?) return options;
    if (pattern.endsWith('/type') && namedParent) {
      return runtimeProtocolFields[parent]!.keys.toList();
    }
    if (pattern == 'proxies/*/plugin') {
      return runtimeProtocolFields['proxies/*/plugin-opts']!.keys.toList();
    }
    if (const {
      'proxies/*/plugin-opts/version-hint',
      'proxies/*/obfs-opts/version-hint',
      'proxies/*/restls-opts/version-hint',
      'proxies/*/xhttp-opts/download-settings/restls-opts/version-hint',
    }.contains(pattern)) {
      return const ['tls12', 'tls13'];
    }
    if (pattern == 'proxies/*/plugin-opts/mode') {
      return pluginModes(_owner(root, path, 'plugin'));
    }
    if (snellSelector) {
      return [
        if (_transportInt(_owner(root, path, 'version')) != 6) ...[
          'http',
          'tls',
        ],
        'shadow-tls',
        'restls',
        'jls',
      ];
    }
    if (pattern == 'proxies/*/mode' && _owner(root, path, 'type') == 'snell') {
      return const ['default', 'unshaped', 'unsafe-raw'];
    }
    if (pattern == 'proxies/*/xhttp-opts/mode') {
      return const ['auto', 'stream-one', 'stream-up', 'packet-up'];
    }
    if (pattern == 'proxies/*/network') {
      return switch (_owner(root, path, 'type')) {
        'vmess' => ['tcp', 'ws', 'http', 'h2', 'grpc', 'mekya', 'mkcp', 'kcp'],
        'vless' => ['tcp', 'ws', 'http', 'h2', 'grpc', 'xhttp'],
        'trojan' => ['tcp', 'ws', 'grpc'],
        'masque' => ['h2', 'h3', 'h3-l4proxy'],
        _ => null,
      };
    }
    return _choices[pattern];
  }

  // Search results and the nested editor must dispatch mode changes
  // through the same isolated Snell draft, including inline provider rows.
  bool get snellSelector =>
      pattern == 'proxies/*/obfs-opts/mode' &&
      _owner(root, path, 'type') == 'snell';

  bool get protocolSelector =>
      datagramObfs ||
      path.last == 'type' && (namedParent || _providersPath.contains(parent)) ||
      pattern == 'proxies/*/plugin' ||
      pattern == 'rule-providers/*/behavior' ||
      pattern == 'proxies/*/network' &&
          _transportFields.containsKey(_owner(root, path, 'type'));

  bool get namedParent =>
      {'proxies/*', 'proxy-groups/*', 'listeners/*'}.contains(parent);
  List<String> get protocols =>
      provider ? _providers : runtimeProtocolFields[pattern]!.keys.toList();
  List<String> get targets => [
    'DIRECT',
    'REJECT',
    'REJECT-DROP',
    'PASS',
    'PASS-RULE',
    if (rule) 'GLOBAL',
    'COMPATIBLE',
    for (final key in [
      'proxies',
      if (pattern != 'proxy-groups/*/empty-fallback') 'proxy-groups',
    ])
      if (root[key] is List)
        for (final item in root[key] as List)
          if (item is Map &&
              item['name'] is String &&
              !(key == path.first &&
                  identical(item, valueAt(root, path.take(2)))))
            item['name'] as String,
  ];

  List<String> names(String key) => root[key] is Map
      ? (root[key] as Map).keys.whereType<String>().toList()
      : [];

  List<String>? get references => switch (pattern) {
    'proxy-groups/*/use/*' => names('proxy-providers'),
    'proxies/*/target-sub-rule' || 'listeners/*/rule' => names('sub-rules'),
    'proxy-groups/*/proxies/*' ||
    'proxy-groups/*/default-selected' ||
    'proxy-groups/*/empty-fallback' ||
    'tunnels/*/proxy' ||
    'listeners/*/proxy' ||
    'proxy-providers/*/proxy' ||
    'rule-providers/*/proxy' ||
    'ntp/dialer-proxy' ||
    'proxies/*/dialer-proxy' ||
    'proxy-providers/*/dialer-proxy' => targets,
    _ => null,
  };
}

bool validRuntimeRanges(String raw, {int max = 65535, int min = 1}) {
  final ranges = raw.trim().split(RegExp('[,/]'));
  if (ranges.length > 28) return false;
  for (final range in ranges) {
    final parts = range.split('-');
    if (parts.length > 2) return false;
    final start = int.tryParse(parts.first, radix: 10);
    final end = int.tryParse(parts.last, radix: 10);
    if (start == null ||
        end == null ||
        start < min ||
        end > max ||
        start > end) {
      return false;
    }
  }
  return true;
}

bool validRuntimeIp(String raw) => InternetAddress.tryParse(raw) != null;

bool validRuntimeCidr(String raw, {int? version}) {
  final parts = raw.split('/');
  if (parts.length != 2) return false;
  final address = InternetAddress.tryParse(parts.first);
  final bits = int.tryParse(parts.last, radix: 10);
  if (address == null || bits == null || bits < 0) return false;
  final ipv6 = address.type == InternetAddressType.IPv6;
  return bits <= (ipv6 ? 128 : 32) &&
      (version == null || version == (ipv6 ? 6 : 4));
}

/// Mirrors rules/common/base.go. Regexes and compound predicates consume all
/// commas up to the final target, whereas ordinary rules have trailing flags.
typedef RuntimeRule = ({
  String type,
  String match,
  String target,
  String flags,
});
const compositeRules = {
  'AND',
  'OR',
  'NOT',
  'SUB-RULE',
  'DOMAIN-REGEX',
  'PROCESS-NAME-REGEX',
  'PROCESS-PATH-REGEX',
};

RuntimeRule splitRuntimeRule(String raw, {bool classical = false}) {
  final parts = raw.split(',').map((v) => v.trim()).toList();
  final type = parts.first.toUpperCase();
  final compact = type == 'MATCH';
  final compound = compositeRules.contains(type);
  if (classical) {
    return (
      type: type,
      match: compound
          ? parts.skip(1).join(',')
          : parts.elementAtOrNull(1) ?? '',
      target: '',
      flags: compound ? '' : parts.skip(2).join(','),
    );
  }
  return (
    type: type,
    match: compact || parts.length < 2
        ? ''
        : compound && parts.length > 2
        ? parts.sublist(1, parts.length - 1).join(',')
        : parts[1],
    target: compound && parts.length > 2
        ? parts.last
        : parts.elementAtOrNull(compact ? 1 : 2) ?? '',
    flags: compound ? '' : parts.skip(compact ? 2 : 3).join(','),
  );
}
