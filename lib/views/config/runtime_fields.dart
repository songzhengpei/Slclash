part of 'runtime_view.dart';

const _names = <String, String>{
  'mode': '代理模式',
  'mixed-port': '混合端口',
  'ipv6': 'IPv6',
  'ipv6-timeout': 'IPv6 超时',
  'fallback-lazy-query': '延迟备用查询',
  'direct-nameserver-follow-policy': '直连解析遵循策略',
  'listen-routing-mark': '监听路由标记',
  'log-level': '日志级别',
  'dns': '域名解析',
  'tun': '虚拟网卡',
  'proxy-groups': '代理组',
  'proxies': '节点',
  'proxy-providers': '节点提供方',
  'rules': '分流规则',
  'rule-providers': '规则提供方',
  'hosts': '主机映射',
  'allow-lan': '允许局域网',
  'external-controller': '本地控制器',
  'tcp-concurrent': '并发连接',
  'unified-delay': '统一延迟',
  'find-process-mode': '进程匹配',
  'sniffer': '流量嗅探',
  'listeners': '自定义监听',
  'geox-url': '地理数据源',
  'geodata-mode': '地理数据模式',
  'geodata-loader': '地理数据加载器',
  'geo-auto-update': '自动更新地理数据',
  'global-ua': '用户代理',
  'port': 'HTTP 端口',
  'socks-port': 'SOCKS 端口',
  'redir-port': '重定向端口',
  'tproxy-port': '透明代理端口',
  'authentication': '身份验证',
  'bind-address': '监听地址',
  'skip-auth-prefixes': '免验证网段',
  'keep-alive-interval': '保活间隔',
  'keep-alive-idle': '空闲时间',
  'disable-keep-alive': '禁用保活',
  'nameserver': '默认解析',
  'default-nameserver': '引导解析',
  'fake-ip-range': '虚拟地址段',
  'fallback': '备用解析',
  'enhanced-mode': '增强模式',
  'enable': '启用',
  'listen': '监听地址',
  'profile': '缓存策略',
  'ntp': '时间同步',
  'sub-rules': '子规则',
  'tunnels': '端口转发',
  'experimental': '实验选项',
  'dialer-ip4p-convert': '转换 IP4P 地址',
  'quic-go-disable-gso': '禁用 QUIC 分段卸载（GSO）',
  'quic-go-disable-ecn': '禁用 QUIC 显式拥塞通知（ECN）',
  'secret': '控制器密钥',
  'interface-name': '出口网卡',
  'lan-allowed-ips': '允许访问网段',
  'lan-disallowed-ips': '禁止访问网段',
  'routing-mark': '路由标记',
  'geo-update-interval': '更新间隔',
  'geosite-matcher': '域名匹配器',
  'global-client-fingerprint': '客户端指纹',
  'etag-support': 'ETag 缓存',
  'tls': 'TLS 安全',
  'use-hosts': '使用主机映射',
  'cache-algorithm': '缓存算法',
  'nameserver-policy': '解析策略',
  'stack': '协议栈',
  'alpn': '应用层协议（ALPN）',
  'client-auth-cert': '客户端认证证书',
  'client-auth-type': '客户端认证方式',
  'ech-key': 'ECH 密钥',
  'max-idle-time': '最大空闲时间',
  'max-udp-relay-packet-size': 'UDP 转发包上限',
  'authentication-timeout': '认证超时',
  'congestion-controller': '拥塞控制',
  'obfs': '混淆',
  'obfs-password': '混淆密码',
  'obfs-min-packet-size': '最小包长',
  'obfs-max-packet-size': '最大包长',
  'hop-interval': '跳跃间隔',
  'handshake-timeout': '握手超时',
  'handshake-mode': '握手模式',
  'multiplexing': '复用级别',
  'tcp-idle-timeout': 'TCP 空闲超时',
  'heartbeat-interval': '心跳间隔',
  'request-timeout': '请求超时',
  'udp-relay-mode': 'UDP 转发模式',
  'disable-sni': '禁用 SNI',
  'skip-cert-verify': '跳过证书验证',
  'sni': '服务器名称（SNI）',
  'lazy': '按需检测',
  'dns-hijack': 'DNS 劫持',
  'max-realms': '域数量上限',
  'max-realms-per-ip': '每个 IP 的域数量上限',
  'realm-name-pattern': '域名匹配表达式',
  'zero-rtt': '0-RTT',
  'max-datagram-frame-size': '数据报帧上限',
  'mtu': '最大传输单元',
  'auto-route': '自动路由',
  'route-address': '路由地址',
  'clash-for-android': 'Android 兼容设置',
  'external-controller-cors': '控制器跨域访问',
  'external-controller-pipe': '控制器命名管道',
  'external-controller-routing-mark': '控制器路由标记',
  'external-controller-tls': '控制器 TLS 监听',
  'external-controller-unix': '控制器 Unix 套接字',
  'external-doh-server': 'DoH 服务路径',
  'external-ui': '外部面板目录',
  'external-ui-name': '外部面板名称',
  'external-ui-url': '外部面板地址',
  'inbound-mptcp': '入站多路径 TCP',
  'inbound-tfo': '入站快速打开',
  'iptables': '防火墙规则',
  'ss-config': 'Shadowsocks 配置',
  'tuic-server': 'TUIC 服务',
  'vmess-config': 'VMess 配置',
  'prefer-h3': '优先使用 HTTP/3',
  'cache-max-size': '最大缓存条数',
  'direct-nameserver': '直连解析',
  'fake-ip-filter': '虚拟地址过滤',
  'fake-ip-filter-mode': '虚拟地址过滤模式',
  'fake-ip-range6': 'IPv6 虚拟地址段',
  'fake-ip-ttl': '虚拟地址有效期',
  'fallback-filter': '备用解析过滤',
  'proxy-server-nameserver': '节点域名解析',
  'proxy-server-nameserver-policy': '节点解析策略',
  'respect-rules': '遵循分流规则',
  'use-system-hosts': '使用系统主机映射',
  'type': '类型',
  'name': '名称',
  'server': '服务器',
  'username': '用户名',
  'password': '密码',
  'users': '用户',
  'target': '目标地址',
  'address': '监听地址',
  'network': '传输协议',
  'timeout': '超时',
  'interval': '间隔',
  'health-check': '健康检查',
  'payload': '内联内容',
  'use': '引用提供方',
  'proxy': '代理目标',
  'ports': '端口范围',
  'sniff': '嗅探协议',
  'override-destination': '覆写目标地址',
  'dialer-proxy': '拨号代理',
  'strategy': '负载均衡策略',
  'behavior': '规则行为',
  'format': '格式',
};
const _groups = [
  [
    'mode',
    'mixed-port',
    'ipv6',
    'dns',
    'log-level',
    'allow-lan',
    'external-controller',
  ],
  [
    'proxies',
    'proxy-groups',
    'proxy-providers',
    'rules',
    'sub-rules',
    'rule-providers',
  ],
  [
    'tun',
    'sniffer',
    'hosts',
    'find-process-mode',
    'tcp-concurrent',
    'unified-delay',
    'global-ua',
    'keep-alive-interval',
    'keep-alive-idle',
    'disable-keep-alive',
  ],
  [
    'port',
    'socks-port',
    'redir-port',
    'tproxy-port',
    'bind-address',
    'listeners',
    'tunnels',
    'authentication',
    'skip-auth-prefixes',
    'lan-allowed-ips',
    'lan-disallowed-ips',
  ],
  [
    'geox-url',
    'geo-auto-update',
    'geo-update-interval',
    'geodata-mode',
    'geodata-loader',
    'geosite-matcher',
  ],
];

bool _secret(List<String> p) => p.any(privateOptionName);

const _accountNames = <String, (String, String)>{
  'username': ('用户名', 'Username'),
  'password': ('密码', 'Password'),
  'tls': ('启用 TLS', 'Enable TLS'),
  'forward': ('由中继指定目标', 'Relay destination'),
  'mux': ('连接复用', 'Multiplexing'),
  'headers': ('代理请求头', 'Proxy headers'),
  'sni': ('服务器名称（SNI）', 'Server name (SNI)'),
  'name-cert-verify': ('证书校验名称', 'Certificate verification name'),
  'skip-cert-verify': ('跳过证书验证', 'Skip certificate verification'),
  'fingerprint': ('服务器证书指纹', 'Server certificate fingerprint'),
  'client-fingerprint': ('客户端指纹', 'Client fingerprint'),
  'certificate': ('客户端证书', 'Client certificate'),
  'private-key': ('客户端私钥', 'Client private key'),
  'private-key-passphrase': ('私钥口令', 'Key passphrase'),
  'host-key': ('服务器公钥', 'Server host keys'),
  'host-key-algorithms': ('服务器公钥算法', 'Host key algorithms'),
  'alpn': ('应用层协议（ALPN）', 'Application protocols (ALPN)'),
  'quic': ('启用 QUIC', 'Enable QUIC'),
  'ech-opts': ('ECH 设置', 'ECH settings'),
  'enable': ('启用 ECH', 'Enable ECH'),
  'config': ('静态 ECH 配置', 'Static ECH configuration'),
  'query-server-name': ('ECH 查询域名', 'ECH query name'),
  'health-check': ('连接健康检查', 'Connection health check'),
  'congestion-controller': ('拥塞控制', 'Congestion control'),
  'cwnd': ('初始拥塞窗口', 'Initial congestion window'),
  'bbr-profile': ('BBR 策略', 'BBR profile'),
  'max-connections': ('最大连接数', 'Maximum connections'),
  'min-streams': ('最小流数', 'Minimum streams'),
  'max-streams': ('最大流数', 'Maximum streams'),
};

String? _accountLabel(RuntimeFieldSpec spec, RuntimeTranslate t) {
  final key = spec.path.last;
  final name = _accountNames[key];
  if (name == null) return null;
  final type = spec.accountType;
  if (type == null) return null;
  if (type == 'ssh' && key == 'private-key') {
    return t('登录私钥', 'Login private key');
  }
  return t(name.$1, name.$2);
}

String? _datagramLabel(RuntimeFieldSpec spec, RuntimeTranslate t) {
  if (spec.packetLabel(t) case final label?) return label;
  final key = spec.path.last;
  final english = const {
    'obfs': 'Obfuscation',
    'obfs-password': 'Obfuscation password',
    'obfs-min-packet-size': 'Minimum packet size',
    'obfs-max-packet-size': 'Maximum packet size',
    'hop-interval': 'Hop interval',
    'handshake-timeout': 'Handshake timeout',
    'handshake-mode': 'Handshake mode',
    'multiplexing': 'Multiplexing',
    'tcp-idle-timeout': 'TCP idle timeout',
    'heartbeat-interval': 'Heartbeat interval',
    'request-timeout': 'Request timeout',
    'udp-relay-mode': 'UDP relay mode',
    'congestion-controller': 'Congestion control',
    'disable-sni': 'Disable SNI',
    'skip-cert-verify': 'Skip certificate verification',
    'sni': 'Server name (SNI)',
    'max-idle-time': 'Idle timeout',
    'authentication-timeout': 'Authentication timeout',
  }[key];
  if (key == 'ports' && spec.datagramType == 'hysteria2') {
    return t('跳跃端口', 'Hopping ports');
  }
  if (key == 'port-range' && spec.datagramType == 'mieru') {
    return t('端口范围', 'Port range');
  }
  if (english == null || spec.datagramType == null) return null;
  return t(spec.datagramObfs ? '混淆方式' : _names[key]!, english);
}

// Only show known wire values. An opaque extension in a recognized field
// remains masked in search, protocol rows and the layer comparison.
String? _datagramSummary(
  RuntimeFieldSpec spec,
  dynamic value,
  RuntimeTranslate t,
) {
  if (value == null) return null;
  if (spec.packetRelay) {
    return switch (value) {
      'quic' => t('单向流', 'QUIC stream'),
      'native' => t('数据报', 'QUIC datagrams'),
      _ => '••••',
    };
  }
  if (spec.packetVersion || spec.packetEncoding) {
    return spec.packetChoiceLabel(value.toString(), t) ?? '••••';
  }
  if (spec.packetFlag) {
    if (value is! bool && value is! int) return '••••';
    return value == true || value is int && value != 0
        ? t('开启', 'On')
        : t('关闭', 'Off');
  }
  if (spec.accountChoices case final known?) {
    if (!known.contains(value)) return '••••';
  }
  if (spec.datagramChoice) {
    if (value == '') {
      return spec.datagramObfs ? t('无', 'None') : t('空', 'Empty');
    }
    if (!spec.choices!.contains(value)) return '••••';
    return switch (value) {
      'HANDSHAKE_DEFAULT' || 'MULTIPLEXING_DEFAULT' => t('默认', 'Default'),
      'HANDSHAKE_STANDARD' => t('标准', 'Standard'),
      'HANDSHAKE_NO_WAIT' => t('不等待', 'No wait'),
      'MULTIPLEXING_OFF' => t('关闭', 'Off'),
      'MULTIPLEXING_LOW' => t('低', 'Low'),
      'MULTIPLEXING_MIDDLE' => t('中', 'Medium'),
      'MULTIPLEXING_HIGH' => t('高', 'High'),
      _ => value.toString(),
    };
  }
  if (const {
        'obfs-min-packet-size',
        'obfs-max-packet-size',
      }.contains(spec.path.last) &&
      spec.datagramType == 'hysteria2') {
    final length = value.toString();
    if (RegExp(r'^[0-9]{1,4}$').hasMatch(length) && int.parse(length) <= 2048) {
      return '$length B';
    }
  }
  return null;
}

extension _RuntimeFields on _RuntimeViewState {
  List<String> _displayPath(List<String> p) {
    final result = [...p];
    for (int i = 0; i < result.length; i++) {
      if (result[i].contains('://')) {
        result[i] = '••••••';
      } else if (i > 0 &&
          const {
            'users',
            'header',
            'headers',
          }.contains(p[i - 1].toLowerCase().replaceAll('ſ', 's'))) {
        final users = valueAt(draft.values, p.take(i));
        if (users is Map) {
          final index = users.keys.toList().indexOf(p[i]);
          result[i] = index < 0 ? '••••••' : '#${index + 1}';
        }
      }
    }
    return result;
  }

  bool _managed(List<String> p) => runtimeManaged(draft.values, p);

  // Keep the editor's literal negative keys. In readings show the feature
  // and its state together, so "disable = on" is never ambiguous.
  String? _disabledFeature(List<String> p) => switch (p) {
    ['experimental', 'quic-go-disable-gso'] => t('QUIC 分段卸载（GSO）', 'QUIC GSO'),
    ['experimental', 'quic-go-disable-ecn'] => t(
      'QUIC 显式拥塞通知（ECN）',
      'QUIC ECN',
    ),
    ['disable-keep-alive'] => t('TCP 保活', 'TCP keep-alive'),
    _ => null,
  };

  String _summary(List<String> p, dynamic v) {
    if (v == null) return '—';
    if (v is Map || v is List) return '${v.length} ${t('项', 'items')}';
    if (p.length > 1) {
      final summary = _datagramSummary(RuntimeFieldSpec(draft.values, p), v, t);
      if (summary != null) return summary;
    }
    if (v is bool && _disabledFeature(p) != null) {
      return v ? t('已禁用', 'Disabled') : t('未禁用', 'Not disabled');
    }
    if (v is bool) return v ? t('开启', 'On') : t('关闭', 'Off');
    if (v == '') return t('空', 'Empty');
    if (_secret(p) || v.toString().contains('://')) return '••••••';
    if (v is num && p.isNotEmpty) {
      final unit = RuntimeFieldSpec(draft.values, p).unit;
      if (unit != null) return '$v $unit';
    }
    return v.toString();
  }

  String _label(String key) => t(_names[key] ?? key, key);
  String _title(List<String> p) {
    final display = _displayPath(p).last;
    if (display != p.last) return display;
    final spec = RuntimeFieldSpec(draft.values, p);
    final label = _accountLabel(spec, t) ?? _datagramLabel(spec, t);
    if (label != null) return label;
    if (p.length == 1 && p.first == 'ipv6') return t('内核 IPv6', 'Core IPv6');
    if (deepConfigEquals(p, dnsIpv6Path)) return 'DNS IPv6';
    if (p.first == 'ntp' && p.length == 2) {
      if (p.last == 'interval') return t('校时间隔', 'Sync interval');
      if (p.last == 'write-to-system') return t('写入系统时钟', 'Set system clock');
      if (p.last == 'dialer-proxy') return t('校时代理', 'Time server proxy');
    }
    if (p.length > 1 && p.last == 'port') return t('端口', 'Port');
    if (p.length > 1 && p.last == 'mode') return t('模式', 'Mode');
    if (p.first == 'proxy-groups' && p.last == 'proxies') {
      return t('组内成员', 'Members');
    }
    if (p.length > 1 && runtimePattern(p).endsWith('/*')) {
      if (valueAt(draft.values, p.take(p.length - 1)) is Map) return p.last;
      return _label(p[p.length - 2]);
    }
    return _label(p.last);
  }

  String _evidence(RuntimeEvidence value) => switch (value) {
    RuntimeEvidence.live =>
      projection.previous ? t('上一版运行', 'Previous runtime') : t('内核运行', 'Live'),
    RuntimeEvidence.parsed =>
      projection.previous ? t('上一版解析', 'Previous parse') : t('内核解析', 'Parsed'),
    RuntimeEvidence.expected => t('预计提交', 'Expected'),
  };

  RuntimeFieldReading _reading(List<String> p) {
    final mapped = correspondingPath(draft.values, projection.saved, p);
    return mapped == null
        ? const RuntimeFieldReading(null, RuntimeEvidence.expected)
        : projection.field(mapped, readback);
  }

  String _readingText(List<String> p, RuntimeFieldReading reading) {
    if (reading.value != null) return _summary(p, reading.value);
    return _detailValue(p, projection.saved);
  }

  bool _edited(List<String> p) {
    final initial = correspondingPath(draft.values, draft.initial, p);
    return initial == null ||
        containsPath(draft.initial, initial) != containsPath(draft.values, p) ||
        !deepConfigEquals(
          valueAt(draft.initial, initial),
          valueAt(draft.values, p),
        );
  }

  String? _notice(List<String> p, RuntimeFieldReading reading, bool edited) {
    final lines = <String>[?RuntimeFieldSpec(draft.values, p).packetNotice(t)];
    final comparison = projection.compare(p, readback);
    if (projection.providerSizes(readback).forPath(p) case final int n) {
      lines.add(
        p.first == 'rule-providers'
            ? t('内核报告 $n 条规则', 'Core reports $n rules')
            : t('内核已载入 $n 个节点', 'Core loaded $n nodes'),
      );
      lines.add(t('仅为本次快照，可能来自缓存。', 'Snapshot only. May be cached.'));
    }
    if (p.length == 1 && p.first == 'external-doh-server') {
      lines.add(
        t(
          '此路径使用本地控制器端口，控制器密钥不保护 DoH 请求。',
          'This path shares the local controller port. Its API secret does not protect DoH requests.',
        ),
      );
    }
    if (p.length == 1 && p.first == 'external-controller') {
      lines.add(
        t(
          '仅限本机访问。其他应用也能访问本机端口，建议设置控制器密钥。',
          'Local apps can also access the loopback port. Set a controller secret.',
        ),
      );
    }
    if (p.length == 1 &&
        const {'geo-auto-update', 'geo-update-interval'}.contains(p.first)) {
      lines.add(
        t(
          '内核保留此值。Android 的检查周期由资源页单独设置。',
          'The core keeps this value. Android uses the schedule on the Resources page.',
        ),
      );
    }
    if (p.first == 'ntp' && p.length == 2) {
      if (p.last == 'interval') {
        lines.add(t('间隔为零时不启动校时服务。', 'A zero interval disables the service.'));
      }
      if (p.last == 'write-to-system') {
        lines.add(
          t(
            '写入系统时钟需要系统权限。应用内校时可独立生效。',
            'Setting the device clock requires system privileges. Core time correction works independently.',
          ),
        );
      }
      if (p.last == 'enable' &&
          !draft.global &&
          !dirty &&
          !projection.previous &&
          reading.evidence == RuntimeEvidence.live &&
          reading.value == true) {
        final state = readback['clockService'];
        if (state case {
          'received': final bool received,
          'writeFailed': final bool failed,
        }) {
          if (received) {
            lines.add(
              failed
                  ? t(
                      '已收到校时响应，写入系统时钟失败。',
                      'Time response received. Could not set the device clock.',
                    )
                  : t(
                      '本次服务已收到校时响应。',
                      'This service has received a time response.',
                    ),
            );
          } else if (!failed) {
            lines.add(t('已启动，尚未收到校时响应。', 'Running. No time response yet.'));
          }
        }
      }
    }
    final configured = comparison.configuredCount;
    final parsed = comparison.parsedCount;
    if (parsed != null) {
      lines.add(
        configured == null
            ? t('解析 $parsed 项', 'Parsed $parsed')
            : p.length == 1 && p.first == 'rules'
            ? t(
                '配置 $configured 条 · 解析 $parsed 条',
                'Configured $configured rules · Parsed $parsed',
              )
            : t(
                '配置 $configured 项 · 解析 $parsed 项',
                'Configured $configured · Parsed $parsed',
              ),
      );
      lines.add(
        t(
          '仅核对数量，内容与实际使用情况未核实。',
          'Count only. Contents and use are unverified.',
        ),
      );
    }
    if (projection.previous &&
        (reading.evidence != RuntimeEvidence.expected ||
            parsed != null ||
            comparison.reasons.contains(RuntimeDifference.version))) {
      final submitted = _detailValue(p, projection.baseline);
      final expected = _detailValue(p, projection.saved);
      lines.add(
        t(
          '上一版提交 $submitted · 当前预计 $expected',
          'Previous submission $submitted · Now expected $expected',
        ),
      );
    }
    if (p.length == 1 &&
        const {
          'keep-alive-interval',
          'keep-alive-idle',
          'disable-keep-alive',
        }.contains(p.first)) {
      lines.add(
        t(
          'Android 版内核始终禁用 TCP 保活。开关和秒数会保留。',
          'The Android core always disables TCP keep-alive. Your switch and timings are retained.',
        ),
      );
    }
    if (p.length == 1 && p.first == 'global-ua') {
      lines.add(
        t(
          '内核下载资源时使用的默认请求头。单独指定的资源请求头优先。',
          'Default User-Agent for core downloads. A resource can override it.',
        ),
      );
    }
    if (p.length == 1 && p.first == 'etag-support') {
      lines.add(
        t(
          '内核更新资源时可用 ETag 发起条件请求，资源未变时沿用缓存。',
          'The core can send conditional requests using ETags and reuse unchanged resources.',
        ),
      );
    }
    if (p.length == 2 && p.first == 'experimental') {
      if (p.last == 'dialer-ip4p-convert') {
        lines.add(
          t(
            '连接时从 IP4P 格式的 IPv6 地址中提取 IPv4 地址和端口。',
            'Extract the IPv4 address and port from an IP4P IPv6 address when dialing.',
          ),
        );
      } else if (_disabledFeature(p) != null) {
        lines.add(
          t(
            '进程开关影响新建 QUIC 套接字。允许使用时仍需系统支持。',
            'This process flag affects new QUIC sockets. Actual use also requires system support.',
          ),
        );
      }
    }
    final matches = valueAt(readback['matchesParsed'], p);
    if (matches is bool) {
      lines.add(
        matches
            ? t('运行值与内核解析一致', 'Matches the parsed value')
            : t('运行值与内核解析不同', 'Differs from the parsed value'),
      );
    }
    final request = valueAt(draft.values, p);
    final dns = deepConfigEquals(p, dnsIpv6Path);
    if (dns && projection.dns.constrained) {
      lines.add(
        t(
          '已保存设置为开启，受内核 IPv6 限制，预计提交为关闭。',
          'Requested on. Core IPv6 is off, so DNS IPv6 defaults to off.',
        ),
      );
    }
    if (!projection.previous &&
        (comparison.reasons.contains(RuntimeDifference.live) ||
            comparison.reasons.contains(RuntimeDifference.parsed))) {
      final saved = _summary(p, valueAt(projection.saved, p));
      lines.add(t('已保存配置预计$saved', 'Saved setting expects $saved'));
    }
    if (draft.global &&
        projection.proposedIntent != null &&
        !deepConfigEquals(
          request,
          valueAt(
            projection.proposedIntent,
            correspondingPath(draft.values, projection.proposedIntent, p) ??
                const [''],
          ),
        )) {
      final value = _summary(p, request);
      lines.add(
        t(
          '全局设置为$value，当前订阅另有覆写。',
          'Global setting $value is overridden locally.',
        ),
      );
    }
    if (projection.pinned.contains(jsonEncode(p))) {
      lines.add(t('草稿已固定设置值', 'Request pinned in draft'));
    }
    if (edited &&
        (projection.proposed == null ||
            !deepConfigEquals(request, valueAt(projection.proposed, p)))) {
      final value = _summary(p, request);
      lines.add(t('草稿设置为$value', 'Draft setting $value'));
    }
    if (dirty && (edited || projection.changed(p))) {
      if (projection.proposed == null) {
        lines.add(t('草稿暂时无法合成', 'Draft cannot be resolved yet'));
      } else {
        final next = _detailValue(p, projection.proposed);
        lines.add(
          p.length == 1 && p.first == 'disable-keep-alive'
              ? t(
                  '草稿中的 TCP 保活设置为$next，Android 仍会禁用。',
                  'Draft TCP keep-alive setting is $next. Android keeps it disabled.',
                )
              : t('保存后预计$next', 'Expected after save $next'),
        );
        if (dns &&
            !projection.dns.constrained &&
            projection.nextDns?.constrained == true) {
          lines.add(t('受内核 IPv6 限制', 'Limited by core IPv6'));
        }
      }
    }
    return lines.isEmpty ? null : lines.join(' · ');
  }

  String _origin(List<String> p) =>
      switch (fieldOrigin(draft.document, draft.values, p)) {
        FieldOrigin.managed => t('平台约束', 'Managed'),
        FieldOrigin.conflict => t('已跳过', 'Skipped'),
        FieldOrigin.local => t('单独覆写', 'Local'),
        FieldOrigin.global => t('全局', 'Global'),
        FieldOrigin.safety => t('安全默认', 'Safety default'),
        FieldOrigin.automaticPort => t('自动避让', 'Auto port'),
        FieldOrigin.unset => t('未设置', 'Unset'),
        FieldOrigin.unknown => t('来源未知', 'Unknown'),
        FieldOrigin.supplied => t('订阅', 'Profile'),
        FieldOrigin.normalized => t('内核规范化', 'Normalized'),
        FieldOrigin.core => t('内核默认', 'Core default'),
        FieldOrigin.script => t('脚本', 'Script'),
        FieldOrigin.dnsPreset => t('DNS 预设', 'DNS preset'),
        FieldOrigin.dnsFallback => t('DNS 自动补全', 'DNS fallback'),
        FieldOrigin.app => t('应用补全', 'App'),
      };

  String _detailValue(List<String> p, dynamic layer) {
    final mapped = correspondingPath(draft.values, layer, p);
    if (mapped == null || !containsPath(layer, mapped)) {
      return t('未设置', 'Unset');
    }
    final value = valueAt(layer, mapped);
    return value == null ? 'null' : _summary(p, value);
  }

  String? _reason(List<String> p) {
    final origin = fieldOrigin(draft.document, draft.values, p);
    final pattern = runtimePattern(p);
    if (p.first == 'clash-for-android') {
      return t(
        '兼容字段。SlClash 使用自己的 Android 设置，不读取此区块。',
        'Compatibility only. SlClash uses its Android settings instead.',
      );
    }
    if (p.first == 'iptables') {
      return t(
        '仅 Linux 使用，Android 不执行此规则。',
        'Linux only. Not applied on Android.',
      );
    }
    if (p.first == 'global-client-fingerprint') {
      return t(
        '当前内核已移除此项。请在节点中设置 client-fingerprint。',
        'Removed by this core. Set client-fingerprint on the proxy.',
      );
    }
    final spec = RuntimeFieldSpec(draft.values, p);
    final note = spec.accountType != null
        ? spec.accountNotice(t)
        : spec.decoderNote(t);
    if (note != null) return note;
    if (pattern.startsWith('experimental/fingerprints')) {
      return t('内核保留此字段，但未核实实际用途。', 'Declared by the core. Use is unverified.');
    }
    if (origin == FieldOrigin.managed) {
      return t(
        '由 Android 网络设置、监听保护或应用缓存路径管理。',
        'Managed by Android networking, listener protection or app cache.',
      );
    }
    if (origin == FieldOrigin.safety) {
      return t('默认不向局域网开放服务。', 'LAN exposure is off by default.');
    }
    if (origin == FieldOrigin.automaticPort) {
      final port = projection.saved['mixed-port'];
      if (port is int && port > 7890) {
        final skipped = port == 7891 ? '7890' : '7890–${port - 1}';
        return t(
          '配置中 $skipped 已占用，已自动避让。',
          'Skipped configured ports $skipped.',
        );
      }
      return t(
        '未固定端口，从 7890 起自动选择。',
        'No fixed port. Automatic selection starts at 7890.',
      );
    }
    if (origin == FieldOrigin.dnsFallback) {
      return t(
        '订阅未启用 DNS，采用预设并补入系统解析。',
        'DNS is off in the profile. Presets include the system resolver.',
      );
    }
    if (origin == FieldOrigin.dnsPreset) {
      return t(
        '在 DNS 页关闭覆写可重新跟随订阅。',
        'Turn off the DNS preset to inherit again.',
      );
    }
    if (origin == FieldOrigin.global || origin == FieldOrigin.local) {
      return t(
        '在对应编辑范围恢复继承，订阅原文不变。',
        'Reset in the matching scope to inherit. Source stays intact.',
      );
    }
    if (origin == FieldOrigin.app) {
      return switch (p.first) {
        'log-level' => t('移动端默认减少日志写入。', 'Reduced logging on mobile.'),
        'find-process-mode' => t(
          '用于匹配 Android 应用进程。',
          'Used for Android process matching.',
        ),
        'ipv6' => t(
          '移动端缺省关闭，VPN 接管单独设置。',
          'Off by default. VPN routing is separate.',
        ),
        'geox-url' || 'geodata-loader' => t(
          '采用应用资源和移动端加载策略。',
          'App resource defaults and mobile loader.',
        ),
        'tcp-concurrent' => t(
          '默认并发尝试连接多个地址。',
          'Try multiple addresses concurrently.',
        ),
        'unified-delay' => t('测速时统一延迟口径。', 'Use a common latency measurement.'),
        'keep-alive-interval' => t(
          '移动端默认保活间隔，单位秒。',
          'Mobile keep-alive interval in seconds.',
        ),
        _ => t(
          '按应用默认或专页设置合成，未改写订阅。',
          'App defaults or dedicated settings. Source unchanged.',
        ),
      };
    }
    return null;
  }

  List<Object> _prioritize(List<Object> rows) {
    if (query.isEmpty) return rows;
    final index = rows.indexWhere(
      (row) => row is List<String> && row.join('.').toLowerCase() == query,
    );
    if (index > 0) rows.insert(0, rows.removeAt(index));
    return rows;
  }

  List<Object> _rows() {
    final data = valueAt(draft.values, path);
    final result = <Object>[];
    if (filter != RuntimeFilter.all && path.isEmpty) {
      return filter == RuntimeFilter.differences
          ? _filteredRows()
          : _prioritize(_filteredRows());
    }
    final keys = <String>{
      if (data is Map) ...data.keys.cast<String>(),
      if (data is List)
        for (int i = 0; i < data.length; i++) '$i',
      if (data is Map) ...runtimeSuggestedFields(draft.values, path),
    };
    if (query.isNotEmpty) {
      void scan(List<String> base, Iterable<String> names) {
        for (final k in names) {
          final p = [...base, k];
          final value = valueAt(draft.values, p);
          String? protocolLabel;
          if ((p.first == 'proxies' && p.length == 3) ||
              (p.first == 'proxy-providers' &&
                  p.length == 5 &&
                  p[2] == 'payload') ||
              (_accountNames.containsKey(k) &&
                  (p.first == 'proxies' || p.first == 'proxy-providers'))) {
            final field = RuntimeFieldSpec(draft.values, p);
            String both(String zh, String en) => '$zh $en';
            protocolLabel =
                _accountLabel(field, both) ?? field.packetLabel(both);
          }
          if (('${p.join('.')} ${_names[k] ?? ''} ${protocolLabel ?? ''}')
              .toLowerCase()
              .contains(query)) {
            result.add(p);
          } else if (value is Map) {
            scan(p, {
              ...value.keys.cast<String>(),
              ...runtimeSuggestedFields(draft.values, p),
            });
          } else if (value is List) {
            if (query.contains('.') ||
                value.any((v) => v is Map || v is List)) {
              scan(p, [for (int i = 0; i < value.length; i++) '$i']);
            }
          } else if (value == null &&
              (p.length == 1 ||
                  query.startsWith('${p.join('.').toLowerCase()}.'))) {
            // Only descend through known object fields. Searching never adds
            // missing objects or overwrites an explicit null.
            scan(p, runtimeSuggestedFields(draft.values, p));
          }
        }
      }

      scan(path, keys);
      return _prioritize(result);
    }
    if (path.isEmpty) {
      final titles = [
        t('常用', 'General'),
        t('代理与分流', 'Proxies & rules'),
        t('网络与解析', 'Network & DNS'),
        t('监听与访问', 'Listeners & access'),
        t('地理数据', 'Geodata'),
      ];
      for (final (i, group) in _groups.indexed) {
        final matches = group.where(keys.remove).toList();
        if (matches.isNotEmpty) {
          result.add(titles[i]);
          for (final k in matches) {
            result.add([k]);
          }
        }
      }
    }
    if (keys.isNotEmpty) {
      result.add(
        path.isEmpty
            ? t('更多内核选项', 'More options')
            : _displayPath(path).join(' / '),
      );
    }
    for (final k in keys) {
      result.add([...path, k]);
    }
    return result;
  }

  Widget _breadcrumbs() {
    final content = valueAt(draft.values, path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(onPressed: () => _open([]), child: Text(t('全部', 'All'))),
            for (int i = 0; i < path.length; i++)
              TextButton(
                onPressed: () => _open(path.sublist(0, i + 1)),
                child: Text('›  ${_label(_displayPath(path)[i])}'),
              ),
          ],
        ),
        if (path.length == 1 && path.first == 'dns')
          Text(
            _dnsStatus,
            style: context.typography.supporting.copyWith(
              color: colors.textSecondary,
            ),
          ),
        if (!_managed(path) &&
            content is Map &&
            const {
              'proxies/*',
              'listeners/*',
              'proxy-groups/*',
              'rule-providers/*',
              'proxy-providers/*',
            }.contains(runtimePattern(path)))
          TextButton(
            onPressed: () => _editProtocol(path),
            child: Text(t('协议编辑器', 'Protocol editor')),
          ),
        if (content is List && content.length > 1)
          Text(
            t('长按条目可调整顺序', 'Hold an item to move it'),
            style: context.typography.supporting.copyWith(
              color: colors.textSecondary,
            ),
          ),
      ],
    );
  }

  Widget _row(List<String> p, bool first, bool last) {
    final k = _displayPath(p).last;
    final spec = RuntimeFieldSpec(draft.values, p);
    final parent = valueAt(draft.values, p.take(p.length - 1));
    final value = valueAt(draft.values, p);
    final nested = value is Map || value is List;
    final locked = _managed(p);
    final edited = _edited(p);
    final label =
        !_secret(p) && parent is List && value is Map && value['name'] is String
        ? value['name'] as String
        : _disabledFeature(p) ?? _title(p);
    // Ordered collections retain the editor's identity and order. A positional
    // match across snapshots could attribute a value to a different node.
    final positional = p.any((part) => int.tryParse(part) != null);
    final showReading = !nested && !positional;
    final reading = _reading(p);
    final notice =
        showReading ||
            filter == RuntimeFilter.differences ||
            (p.length == 2 &&
                projection.providerSizes(readback).forPath(p) != null)
        ? _notice(p, reading, edited)
        : spec.packetNotice(t) ??
              (spec.tuicDisableSni
                  ? spec.decoderNote(t)
                  : const {
                      'host-key',
                      'skip-cert-verify',
                      'headers',
                      'udp',
                    }.contains(k)
                  ? spec.accountNotice(t)
                  : null);
    final summary = parent is List && value is! Map
        ? _summary(p, value)
        : label;
    final right = parent is List && value is! Map
        ? ''
        : value is Map && parent is List && value['type'] is String
        ? value['type'] as String
        : showReading
        ? _readingText(p, reading)
        : _summary(p, value);
    final small = [
      if (showReading && reading.value != null)
        reading.evidence == RuntimeEvidence.expected
            ? t('预计', 'Expected')
            : _evidence(reading.evidence),
      if (query.isNotEmpty || path.isEmpty && filter != RuntimeFilter.all)
        _displayPath(p).join('.')
      else if (parent is List)
        '#${int.parse(k) + 1}'
      else if (label != k)
        k,
      if (showReading &&
          reading.value != null &&
          query.isEmpty &&
          reading.evidence == RuntimeEvidence.expected)
        _origin(p),
      if (edited && !showReading) t('草稿', 'Edited'),
    ].join(' · ');
    final radius = BorderRadius.vertical(
      top: Radius.circular(first ? 19 : 0),
      bottom: Radius.circular(last ? 19 : 0),
    );
    return Material(
      color: colors.card,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => nested ? _open(p) : _edit(p),
        onLongPress: () => _edit(p),
        child: Padding(
          padding: const EdgeInsets.only(left: 15),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 11, 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: right.length <= 2
                          ? 8
                          : right.length <= 8
                          ? 5
                          : 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.typography.rowTitle.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          if (small.isNotEmpty)
                            Text(
                              small,
                              maxLines: query.isEmpty ? 2 : 3,
                              overflow: TextOverflow.ellipsis,
                              style: context.typography.supporting.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (right.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: Text(
                          right,
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.typography.supporting.copyWith(
                            color: edited
                                ? colors.primary
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    SlIcon(
                      locked ? SurgeIcons.lock : SurgeIcons.chevronRight,
                      color: colors.textSecondary,
                      size: 17,
                    ),
                  ],
                ),
              ),
              if (notice != null)
                Padding(
                  padding: const EdgeInsets.only(right: 14, bottom: 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      notice,
                      style: context.typography.supporting.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              if (!last)
                Divider(
                  height: 1,
                  thickness: colors.spacing.hairline,
                  color: colors.separator,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _add() async {
    if (_managed(path)) {
      _message(t('此列表由平台管理', 'Managed by the platform'));
      return;
    }
    final origin = draft;
    final scope = origin.scope;
    final parent = valueAt(draft.values, path);
    String? key;
    if (parent is List) {
      key = '${parent.length}';
    } else if (parent is Map) {
      final pattern = runtimePattern(path);
      final choices = pattern == 'sniffer/sniff'
          ? const ['TLS', 'HTTP', 'QUIC']
          : null;
      final label = switch (pattern) {
        'sniffer/sniff' => t('嗅探协议', 'Sniffer protocol'),
        'dns/nameserver-policy' ||
        'dns/proxy-server-nameserver-policy' ||
        'hosts' => t('域名或匹配规则', 'Domain or pattern'),
        'proxy-providers' || 'rule-providers' => t('提供方名称', 'Provider name'),
        'sub-rules' => t('子规则名称', 'Sub-rule name'),
        'listeners/*/users' || 'tuic-server/users' => t('用户标识', 'User ID'),
        _ =>
          pattern.endsWith('/headers') || pattern.endsWith('/header')
              ? t('请求头名称', 'Header name')
              : t('新字段', 'New field'),
      };
      String text = '';
      String? error;
      key = await showDialog<String>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, redraw) {
            void next() {
              final name = text.trim();
              if (name.isEmpty || parent.containsKey(name)) {
                redraw(
                  () => error = name.isEmpty
                      ? t('请填写名称', 'Name required')
                      : t('此字段已存在', 'Key already exists'),
                );
                return;
              }
              Navigator.pop(c, name);
            }

            return AlertDialog(
              scrollable: true,
              title: Text(label),
              content: choices != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final choice in choices)
                          ListTile(
                            title: Text(choice),
                            enabled: !parent.containsKey(choice),
                            onTap: () => Navigator.pop(c, choice),
                          ),
                      ],
                    )
                  : TextField(
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: _secret(path),
                      enableIMEPersonalizedLearning: !_secret(path),
                      decoration: InputDecoration(errorText: error),
                      onSubmitted: (_) => next(),
                      onChanged: (v) => text = v,
                    ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: Text(t('取消', 'Cancel')),
                ),
                if (choices == null)
                  TextButton(onPressed: next, child: Text(t('下一步', 'Next'))),
              ],
            );
          },
        ),
      );
    }
    if (_current(origin, scope) && key != null) {
      await _edit([...path, key], adding: true);
    }
  }

  Widget _sourceSteps(List<String> p) {
    final before = draft.document.input.parts;
    final layers = <String, dynamic>{
      if (before != null) t('订阅源值', 'Source'): before.source,
      if (before != null) t('规范化', 'Normalized'): before.normalized,
      if (draft.document.input.scriptResult case final Document script)
        t('脚本处理后', 'Script result'): script,
      t('应用补全后', 'After app defaults'): draft.document.inherited,
      t('含全局覆写', 'With global edits'): projection.withGlobal,
      t('含本订阅覆写', 'With local edits'): projection.intent,
      t('预计提交', 'Expected submission'): projection.saved,
      if (dirty && projection.proposed != null)
        t('保存后预计', 'After save'): projection.proposed,
      if (projection.submitted != null)
        t('上次提交', 'Last submission'): projection.submitted,
      if (containsPath(readback['parsed'], p))
        _evidence(RuntimeEvidence.parsed): readback['parsed'],
      if (containsPath(readback['live'], p))
        _evidence(RuntimeEvidence.live): readback['live'],
    };
    // Never compare redacted strings or list lengths for equality.
    final changed = <Widget>[], repeated = <Widget>[];
    dynamic previous;
    bool? present;
    for (final layer in layers.entries) {
      final path = correspondingPath(draft.values, layer.value, p);
      final exists = path != null && containsPath(layer.value, path);
      final value = exists ? valueAt(layer.value, path) : null;
      final same = present == exists && deepConfigEquals(previous, value);
      (same ? repeated : changed).add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '${layer.key}   ${_detailValue(p, layer.value)}',
            style: context.typography.supporting,
          ),
        ),
      );
      previous = value;
      present = exists;
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        t('值从哪来', 'Value history'),
        style: context.typography.supporting,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (before == null)
          Text(
            t('缺少订阅源值', 'Source unavailable'),
            style: context.typography.supporting,
          ),
        ...changed,
        if (repeated.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              t(
                '相同值 · ${repeated.length} 层',
                'Unchanged · ${repeated.length} stages',
              ),
              style: context.typography.supporting,
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: repeated,
          ),
        if (containsPath(runtimeDefaults, p))
          Text(
            t(
              '内核缺省参考   ${_detailValue(p, runtimeDefaults)}',
              'Default reference   ${_detailValue(p, runtimeDefaults)}',
            ),
            style: context.typography.supporting,
          ),
      ],
    );
  }

  Future<void> _edit(List<String> p, {bool adding = false}) async {
    final origin = draft;
    final scope = origin.scope;
    final container = valueAt(draft.values, p.take(p.length - 1));
    final value = valueAt(draft.values, p);
    final name = p.last;
    final spec = RuntimeFieldSpec(draft.values, p);
    final locked = _managed(p);
    if (!locked && selectorNeedsYaml(draft.values, p)) {
      _message(_selectorAliasWarning(t));
      return;
    }
    if (!locked &&
        (spec.snellSelector || spec.protocolSelector && container is Map)) {
      await _editProtocol(
        p.sublist(0, p.length - (spec.snellSelector ? 2 : 1)),
      );
      return;
    }
    final list = container is List;
    final owns =
        fieldOrigin(draft.document, draft.values, p) ==
        (draft.global ? FieldOrigin.global : FieldOrigin.local);
    final canReset =
        !list &&
        (owns || _edited(p) || projection.pinned.contains(jsonEncode(p))) &&
        correspondingPath(draft.values, draft.inherited, p) != null;
    final canPin =
        !list &&
        !owns &&
        !projection.pinned.contains(jsonEncode(p)) &&
        containsPath(draft.values, p) &&
        value is! List &&
        value is! Map &&
        (!p.any((part) => int.tryParse(part) != null) ||
            namedRow(draft.values, p) != null);
    final control = RuntimeFieldControl(spec, value, t);
    final choice = await showDialog<(String, dynamic)>(
      context: context,
      builder: (c) => ValueListenableBuilder<int>(
        valueListenable: _evidenceRevision,
        builder: (c, revision, _) {
          if (!mounted || !identical(snapshot?.draft, origin)) {
            return AlertDialog(
              content: Text(
                settingsText(
                  c,
                  '订阅已切换，请重新打开。',
                  'Profile changed. Reopen this field.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: Text(settingsText(c, '关闭', 'Close')),
                ),
              ],
            );
          }
          final reading = _reading(p);
          final notice = _notice(p, reading, _edited(p));
          return StatefulBuilder(
            builder: (c, redraw) {
              void finish() {
                final parsed = control.parse();
                if (control.error != null) {
                  redraw(() {});
                  control.revealError();
                  return;
                }
                Navigator.pop(c, ('set', parsed));
              }

              return AlertDialog(
                scrollable: true,
                constraints: const BoxConstraints(maxWidth: 324),
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                titlePadding: const EdgeInsets.fromLTRB(20, 22, 20, 17),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                actionsPadding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                title: Text(_title(p), textAlign: TextAlign.center),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _displayPath(p).join(' / '),
                      style: context.typography.supporting,
                    ),
                    if (adding &&
                        (spec.accountType != null ||
                            spec.packetNotice(t) != null) &&
                        notice != null)
                      Text(notice, style: context.typography.supporting),
                    if (!adding) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${_evidence(reading.evidence)}   ${_readingText(p, reading)}',
                        style: context.typography.rowTitle,
                      ),
                      if (stale)
                        Text(
                          t(
                            '快照已过期 · 仅显示预计值',
                            'Stale snapshot · Expected values only',
                          ),
                        ),
                      if (notice != null)
                        Text(notice, style: context.typography.supporting),
                      Text(
                        [_origin(p), ?_reason(p)].join(' · '),
                        style: context.typography.supporting,
                      ),
                      if (projection
                          .compare(p, readback)
                          .reasons
                          .contains(RuntimeDifference.noBaseline))
                        Text(
                          t(
                            '只有读数，缺少可比基准。',
                            'Reading only. No comparable baseline.',
                          ),
                          style: context.typography.supporting,
                        ),
                      _sourceSteps(p),
                      if (!locked)
                        Text(
                          t('编辑设置值', 'Edit requested value'),
                          style: context.typography.supporting,
                        ),
                    ],
                    const SizedBox(height: 8),
                    if (locked)
                      Text(
                        t(
                          '由 Android 或应用托管，请使用对应的网络设置。',
                          'Managed by Android or the app. Use network settings.',
                        ),
                      )
                    else ...[
                      control.build(c, redraw),
                      if (!adding && canPin)
                        Text(
                          t(
                            '写入草稿只记录改动。固定则保留原值，不再跟随上层变化。',
                            'Apply records edits. Pin keeps the original value even if the inherited value changes.',
                          ),
                          style: context.typography.supporting,
                        ),
                      if (!adding)
                        Wrap(
                          children: [
                            if (canReset)
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(c, ('reset', null)),
                                child: Text(
                                  t(
                                    '恢复跟随 · ${_detailValue(p, draft.inherited)}',
                                    'Inherit · ${_detailValue(p, draft.inherited)}',
                                  ),
                                ),
                              ),
                            if (canPin)
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(c, ('pin', null)),
                                child: Text(
                                  t(
                                    '固定设置值 · ${_detailValue(p, draft.values)}',
                                    'Pin request · ${_detailValue(p, draft.values)}',
                                  ),
                                ),
                              ),
                            if (list) ...[
                              if (int.parse(name) > 0)
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(c, ('move', -1)),
                                  child: Text(t('上移', 'Up')),
                                ),
                              if (int.parse(name) + 1 < container.length)
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(c, ('move', 1)),
                                  child: Text(t('下移', 'Down')),
                                ),
                            ],
                            if (list ||
                                container is Map && container.containsKey(name))
                              PopupMenuButton<String>(
                                tooltip: t('移除操作', 'Removal options'),
                                icon: const SlIcon(SurgeIcons.more),
                                onSelected: (action) =>
                                    Navigator.pop(c, (action, null)),
                                itemBuilder: (c) => [
                                  PopupMenuItem(
                                    value: 'remove',
                                    child: Text(
                                      list
                                          ? t('删除此条目', 'Delete entry')
                                          : t('显式移除键', 'Remove key explicitly'),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                    ],
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: Text(t('关闭', 'Close')),
                  ),
                  if (!locked)
                    FilledButton(
                      onPressed: control.ready ? finish : null,
                      child: Text(t('写入草稿', 'Apply to draft')),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
    if (choice == null || !_current(origin, scope)) return;
    if (choice.$1 == 'remove' &&
        (!await _confirm(
              list
                  ? t('删除此条目？', 'Delete entry?')
                  : t('从草稿移除键？', 'Remove this key?'),
              t(
                '保存后会尝试移除此项，不再跟随上层值。内核仍可能使用缺省值。',
                'Saving requests removal. The core may apply a default.',
              ),
              t('从草稿移除', 'Remove from draft'),
            ) ||
            !_current(origin, scope))) {
      return;
    }
    _update(() {
      switch (choice.$1) {
        case 'pin':
          draft.pin(p);
        case 'reset':
          draft.reset(p);
        case 'remove':
          draft.update(p, null, remove: true);
        case 'move':
          final index = int.parse(name);
          final items = container as List;
          items.insert(index + (choice.$2 as int), items.removeAt(index));
        default:
          for (int i = 1; i < p.length; i++) {
            final prefix = p.sublist(0, i);
            if (valueAt(draft.values, prefix) == null) {
              draft.update(prefix, <String, dynamic>{});
            }
          }
          draft.update(p, choice.$2);
      }
    });
    if (choice.$1 == 'set' && (choice.$2 is Map || choice.$2 is List)) _open(p);
  }
}
