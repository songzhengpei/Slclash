part of 'runtime_view.dart';

const _names = <String, String>{
  'bypass': '绕过的目标地址',
  'dns-redirect': '防火墙 DNS 重定向',
  'inbound-interface': '入站网卡',
  'write-to-system': '写入系统时钟',
  'custom-certifactes': '自定义证书',
  'cwnd': '初始拥塞窗口',
  'auto-detect-interface': '自动选择出口网卡',
  'auto-redirect': '自动重定向',
  'auto-redirect-input-mark': '重定向入站标记',
  'auto-redirect-iproute2-fallback-rule-index': '重定向备用路由规则编号',
  'auto-redirect-output-mark': '重定向出站标记',
  'device': '虚拟网卡名称',
  'disable-icmp-forwarding': '停用 ICMP 转发',
  'dns-mode': '虚拟网卡 DNS 模式',
  'endpoint-independent-nat': '端点无关 NAT',
  'exclude-dst-port': '排除的目标端口',
  'exclude-dst-port-range': '排除的目标端口范围',
  'exclude-interface': '排除的网卡',
  'exclude-mac-address': '排除的 MAC 地址',
  'exclude-package': '排除的应用包名',
  'exclude-src-port': '排除的来源端口',
  'exclude-src-port-range': '排除的来源端口范围',
  'exclude-uid': '排除的用户 ID',
  'exclude-uid-range': '排除的用户 ID 范围',
  'file-descriptor': '虚拟网卡文件描述符',
  'gso': '通用分段卸载（GSO）',
  'gso-max-size': 'GSO 分段大小上限',
  'icmp-timeout': 'ICMP 超时',
  'include-android-user': '接管的 Android 用户',
  'include-interface': '接管的网卡',
  'include-mac-address': '接管的 MAC 地址',
  'include-package': '接管的应用包名',
  'include-uid': '接管的用户 ID',
  'include-uid-range': '接管的用户 ID 范围',
  'inet4-route-address': 'IPv4 路由地址',
  'inet4-route-exclude-address': 'IPv4 排除路由地址',
  'inet6-address': '虚拟网卡 IPv6 地址',
  'inet6-route-address': 'IPv6 路由地址',
  'inet6-route-exclude-address': 'IPv6 排除路由地址',
  'iproute2-rule-index': '路由规则编号',
  'iproute2-table-index': '路由表编号',
  'loopback-address': '回环地址',
  'processors-per-channel': '每个通道的处理器数量',
  'recvmsgx': '批量接收数据报',
  'route-address-set': '路由地址集合',
  'route-exclude-address': '排除的路由地址',
  'route-exclude-address-set': '排除的路由地址集合',
  'sendmsgx': '批量发送数据报',
  'strict-route': '严格路由',
  'udp-timeout': 'UDP 超时',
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
  'allow-lan': '允许局域网访问',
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
  'nameserver': 'DNS 服务器',
  'default-nameserver': '初始 DNS 服务器',
  'fake-ip-range': '虚拟地址段',
  'fallback': '备用 DNS 服务器',
  'enhanced-mode': '解析模式',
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
  'append-system-dns': '添加系统 DNS',
  'ui-subtitle-pattern': '副标题格式',
  'allow-origins': '允许的来源',
  'allow-private-network': '允许访问专用网络',
  'domain': '域名',
  'geoip-code': '国家或地区代码',
  'geoip': 'GeoIP',
  'geosite': 'GeoSite',
  'ipcidr': 'IP 网段',
  'asn': 'ASN',
  'mmdb': 'MMDB',
  'store-selected': '记住节点选择',
  'store-fake-ip': '保存虚拟地址',
  'force-domain': '强制嗅探域名',
  'skip-domain': '跳过嗅探的域名',
  'skip-src-address': '跳过嗅探的来源地址',
  'skip-dst-address': '跳过嗅探的目标地址',
  'force-dns-mapping': '嗅探 DNS 映射的连接',
  'parse-pure-ip': '嗅探直接访问 IP 的连接',
  'sniffing': '嗅探协议',
  'port-whitelist': '允许的端口',
  'fingerprints': '指纹',
  'url': '地址',
  'path': '文件路径',
  'filter': '筛选条件',
  'exclude-filter': '排除条件',
  'udp': 'UDP',
  'headers': '请求头',
  'header': '请求头',
  'private-key': '私钥',
  'certificate': '证书',
  'key': '密钥',
  'cipher': '加密方式',
  'token': '令牌',
  'uuid': 'UUID',
};

const _englishNames = <String, String>{
  'mode': 'Proxy mode',
  'mixed-port': 'HTTP and SOCKS port',
  'ipv6': 'IPv6',
  'ipv6-timeout': 'IPv6 timeout',
  'log-level': 'Log level',
  'dns': 'DNS',
  'tun': 'Virtual network adapter',
  'proxy-groups': 'Proxy groups',
  'proxies': 'Proxies',
  'proxy-providers': 'Proxy providers',
  'rules': 'Routing rules',
  'rule-providers': 'Rule providers',
  'hosts': 'Host mappings',
  'allow-lan': 'Local network access',
  'external-controller': 'Local controller',
  'tcp-concurrent': 'Parallel connections',
  'unified-delay': 'Consistent latency tests',
  'find-process-mode': 'Process matching',
  'sniffer': 'Traffic inspection',
  'listeners': 'Custom listeners',
  'geox-url': 'Geodata sources',
  'geodata-loader': 'Geodata loading',
  'geo-auto-update': 'Update geodata automatically',
  'global-ua': 'Download user agent',
  'port': 'HTTP port',
  'socks-port': 'SOCKS port',
  'redir-port': 'Redirect port',
  'tproxy-port': 'Transparent proxy port',
  'bind-address': 'Listen address',
  'skip-auth-prefixes': 'Networks without authentication',
  'keep-alive-interval': 'Keep-alive interval',
  'keep-alive-idle': 'Idle time',
  'disable-keep-alive': 'Disable TCP keep-alive',
  'nameserver': 'DNS servers',
  'default-nameserver': 'Bootstrap DNS servers',
  'direct-nameserver': 'Direct DNS servers',
  'direct-nameserver-follow-policy': 'Apply DNS policies to direct connections',
  'fake-ip-range': 'Virtual address range',
  'fake-ip-range6': 'Virtual IPv6 address range',
  'fake-ip-filter': 'Virtual address filter',
  'fake-ip-filter-mode': 'Virtual address filter mode',
  'fake-ip-ttl': 'Virtual address lifetime',
  'fallback': 'Fallback DNS',
  'fallback-lazy-query': 'Delay fallback queries',
  'fallback-filter': 'Fallback conditions',
  'proxy-server-nameserver': 'Proxy host DNS',
  'proxy-server-nameserver-policy': 'Proxy host DNS policies',
  'respect-rules': 'Follow routing rules',
  'use-system-hosts': 'Use system host mappings',
  'prefer-h3': 'Prefer HTTP/3',
  'cache-max-size': 'Maximum cache entries',
  'listen': 'Listen address',
  'profile': 'Saved preferences',
  'ntp': 'Time sync',
  'sub-rules': 'Rule sets',
  'tunnels': 'Port forwarding',
  'experimental': 'Experimental options',
  'dialer-ip4p-convert': 'IP4P address conversion',
  'quic-go-disable-gso': 'Disable QUIC GSO',
  'quic-go-disable-ecn': 'Disable QUIC ECN',
  'secret': 'Controller secret',
  'interface-name': 'Outbound interface',
  'lan-allowed-ips': 'Allowed networks',
  'lan-disallowed-ips': 'Blocked networks',
  'geo-update-interval': 'Geodata update interval',
  'geosite-matcher': 'Domain matching',
  'global-client-fingerprint': 'Client fingerprint',
  'etag-support': 'ETag caching',
  'tls': 'TLS',
  'use-hosts': 'Use host mappings',
  'nameserver-policy': 'DNS policies',
  'stack': 'Network stack',
  'dns-hijack': 'DNS interception',
  'mtu': 'MTU',
  'clash-for-android': 'Android compatibility',
  'external-controller-cors': 'Controller cross-origin access',
  'external-controller-pipe': 'Controller named pipe',
  'external-controller-routing-mark': 'Controller routing mark',
  'external-controller-tls': 'Controller TLS listener',
  'external-controller-unix': 'Controller Unix socket',
  'external-doh-server': 'DNS over HTTPS path',
  'external-ui': 'Dashboard folder',
  'external-ui-name': 'Dashboard name',
  'external-ui-url': 'Dashboard address',
  'inbound-mptcp': 'Incoming multipath TCP',
  'inbound-tfo': 'Incoming TCP Fast Open',
  'iptables': 'Firewall rules',
  'ss-config': 'Shadowsocks settings',
  'tuic-server': 'TUIC server',
  'vmess-config': 'VMess settings',
  'payload': 'Inline content',
  'use': 'Providers',
  'network': 'Transport',
  'proxy': 'Proxy target',
  'ports': 'Port range',
  'sniff': 'Protocols',
  'dialer-proxy': 'Connection proxy',
  'url': 'URL',
  'udp': 'UDP',
  'uuid': 'UUID',
  'geoip': 'GeoIP',
  'geosite': 'GeoSite',
  'ipcidr': 'IP ranges',
  'geoip-code': 'Country or region code',
  'asn': 'ASN',
  'mmdb': 'MMDB',
  'store-selected': 'Remember proxy choices',
  'store-fake-ip': 'Save virtual addresses',
};

// Values are translated only for exact, public settings. Never translate a
// user-defined rule target, provider name or unrecognized protocol option.
String? _settingOption(String pattern, String value, RuntimeTranslate t) =>
    switch ((pattern, value)) {
      ('mode', 'rule') => t('按规则分流', 'Rules'),
      ('mode', 'global') => t('全局代理', 'Global proxy'),
      ('mode', 'direct') => t('全部直连', 'Direct'),
      ('log-level', 'silent') => t('关闭', 'Off'),
      ('log-level', 'error') => t('错误', 'Errors'),
      ('log-level', 'warning') => t('警告', 'Warnings'),
      ('log-level', 'info') => t('常规', 'Info'),
      ('log-level', 'debug') => t('调试', 'Debug'),
      ('find-process-mode', 'strict') => t('按需匹配', 'As needed'),
      ('find-process-mode', 'always') => t('始终匹配', 'Always'),
      ('find-process-mode', 'off') => t('关闭', 'Off'),
      ('geodata-loader', 'memconservative') => t('节省内存', 'Save memory'),
      ('geodata-loader', 'standard') => t('标准', 'Standard'),
      ('dns/fake-ip-filter-mode', 'blacklist') => t(
        '排除列表中的域名',
        'Exclude listed domains',
      ),
      ('dns/fake-ip-filter-mode', 'whitelist') => t(
        '仅列表中的域名',
        'Listed domains only',
      ),
      ('dns/fake-ip-filter-mode', 'rule') => t('按规则处理', 'Use rules'),
      ('external-controller', '') => t('关闭', 'Off'),
      ('external-controller', '127.0.0.1:9090') => t(
        '仅本机 · 9090',
        'Local only · 9090',
      ),
      _ => null,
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
          const {'users', 'header', 'headers', 'ws-headers'}.contains(
            p[i - 1].toLowerCase().replaceAll('ſ', 's').replaceAll('_', '-'),
          )) {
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
    if (v is Map || v is List) {
      return t('${v.length} 项', v.length == 1 ? '1 item' : '${v.length} items');
    }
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

  String _settingValue(List<String> p, dynamic v) {
    if (v == null) {
      return containsPath(draft.values, p) ? 'null' : t('未设置', 'Unset');
    }
    if (v is String && (p.length == 1 || p.length == 2 && p.first == 'dns')) {
      if (_settingOption(p.join('/'), v, t) case final option?) return option;
    }
    return _summary(p, v);
  }

  String _label(String key) {
    if (!_names.containsKey(key)) return key;
    final en =
        _englishNames[key] ??
        '${key[0].toUpperCase()}${key.substring(1).replaceAll('-', ' ')}';
    return t(_names[key]!, en);
  }

  String _title(List<String> p) {
    final display = _displayPath(p).last;
    if (display != p.last) return display;
    final spec = RuntimeFieldSpec(draft.values, p);
    final label = _accountLabel(spec, t) ?? _datagramLabel(spec, t);
    if (label != null) return label;
    if (p.length == 1 && p.first == 'ipv6') return 'IPv6';
    if (p.length == 2 && p.last == 'enable') {
      return switch (p.first) {
        'dns' => t('启用 DNS', 'Enable DNS'),
        'ntp' => t('自动校时', 'Automatic time sync'),
        'sniffer' => t('启用流量嗅探', 'Inspect traffic'),
        'tun' => t('启用虚拟网卡', 'Enable virtual network adapter'),
        'tuic-server' => t('启用 TUIC 服务', 'Enable TUIC server'),
        _ => _label(p.last),
      };
    }
    if (deepConfigEquals(p, dnsIpv6Path)) {
      if (path.firstOrNull == 'dns' ||
          _home && widget.section == RuntimeSection.dns) {
        return t('IPv6 地址解析', 'Resolve IPv6 addresses');
      }
      return 'DNS IPv6';
    }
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

  String _contextName(List<String> p) {
    final parent = valueAt(draft.values, p.take(p.length - 1));
    if (parent is! List) return _title(p);
    final item = valueAt(draft.values, p);
    if (!_secret(p) && item is Map && item['name'] is String) {
      final name = item['name'] as String;
      if (name.isNotEmpty && !name.contains('://')) return name;
    }
    final label = _title(p);
    final title = label == p.last ? _title(p.sublist(0, p.length - 1)) : label;
    return '$title #${int.parse(p.last) + 1}';
  }

  String? _rowStatus(List<String> p, Object? value) {
    if (draft.global) return null;
    // A list index alone cannot identify the same item across sessions.
    if (p.any((k) => int.tryParse(k) != null)) return null;
    if (deepConfigEquals(p, dnsIpv6Path) &&
        projection.nextDns?.constrained == true) {
      return t('需先开启 IPv6', 'Requires IPv6');
    }
    final reading = _reading(p);
    if (reading.evidence != RuntimeEvidence.expected &&
        !equivalentValue(p, value, reading.value)) {
      final current = _settingValue(p, reading.value);
      if (reading.evidence == RuntimeEvidence.live) {
        return projection.previous
            ? t('上一版运行中 · $current', 'Previous version running · $current')
            : t('运行中 · $current', 'In use · $current');
      }
      return projection.previous
          ? t('上一版解析为 $current', 'Previous version read as $current')
          : t('读取为 $current', 'Read as $current');
    }
    if (filter == RuntimeFilter.differences && path.isEmpty) {
      final comparison = projection.compare(p, readback);
      if (comparison.parsedCount case final count?) {
        return t(
          '读取到 $count 项，仅核对数量',
          count == 1
              ? 'Read 1 item. Count only.'
              : 'Read $count items. Count only.',
        );
      }
      if (comparison.reasons.contains(RuntimeDifference.version)) {
        final previous = _detailValue(p, projection.baseline);
        return t('上一版 · $previous', 'Previous version · $previous');
      }
    }
    return null;
  }

  Widget _breadcrumbs() {
    final content = valueAt(draft.values, path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (path.length > 1)
              TextButton(
                onPressed: () => _open([]),
                child: Text(t('全部设置', 'All settings')),
              ),
            for (int i = 1; i < path.length; i++)
              TextButton(
                onPressed: () => _open(path.sublist(0, i)),
                child: Text('›  ${_contextName(path.sublist(0, i))}'),
              ),
          ],
        ),
        if (!draft.global && path.length == 1 && path.first == 'dns')
          ExpansionTile(
            key: const ValueKey('runtime-dns-details'),
            tilePadding: EdgeInsets.zero,
            title: Text(
              t('DNS 运行详情', 'DNS details'),
              style: context.typography.rowTitle,
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _dnsStatus,
                style: context.typography.supporting.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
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
            child: Text(t('编辑协议', 'Edit protocol')),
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
    final parent = valueAt(draft.values, p.take(p.length - 1));
    final value = valueAt(draft.values, p);
    final nested = value is Map || value is List;
    final locked = _managed(p);
    final key = jsonEncode(p);
    final edited =
        dirty &&
        (_edited(p) ||
            projection.pinned.contains(key) ||
            draft.resetKeys.contains(key));
    final listItem = parent is List;
    final summary = listItem && !nested
        ? _summary(p, value)
        : listItem
        ? _contextName(p)
        : _disabledFeature(p) ?? _title(p);
    final groupKind = p.length == 2 && p.first == 'proxy-groups' && value is Map
        ? switch (value['type']) {
            'select' => t('手动选择', 'Manual'),
            'url-test' => t('自动选择', 'Automatic'),
            'fallback' => t('故障切换', 'Fallback'),
            'load-balance' => t('负载均衡', 'Load balance'),
            _ => null,
          }
        : null;
    final right = listItem && !nested
        ? ''
        : value is Map && listItem && value['type'] is String
        ? groupKind ?? value['type'] as String
        : _settingValue(p, value);
    final showParent =
        query.isNotEmpty || path.isEmpty && filter != RuntimeFilter.all;
    final small = [
      if (showParent && p.length > 1 && !deepConfigEquals(p, dnsIpv6Path))
        _contextName(p.sublist(0, p.length - 1)),
      if (edited) t('未保存', 'Unsaved'),
      if (!listItem) ?_rowStatus(p, value),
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
        key: ValueKey('runtime-field-${jsonEncode(_displayPath(p))}'),
        onTap: () => nested ? _open(p) : _edit(p),
        onLongPress: () => _edit(p),
        child: Padding(
          padding: const EdgeInsets.only(left: 15),
          child: Column(
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.fromLTRB(0, 12, 11, 12),
                child: LayoutBuilder(
                  builder: (c, bounds) => Row(
                    children: [
                      Expanded(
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
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: bounds.maxWidth * 0.43,
                          ),
                          child: Text(
                            right,
                            textAlign: TextAlign.end,
                            maxLines: 2,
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
              : t('添加设置', 'Add setting'),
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
              constraints: const BoxConstraints(minWidth: 324, maxWidth: 324),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 24,
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 22, 20, 17),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              actionsPadding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              title: Text(label, textAlign: TextAlign.center),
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
                  FilledButton(onPressed: next, child: Text(t('下一步', 'Next'))),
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
      if (!draft.global) ...{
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
      },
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                '其他来源（${repeated.length}）',
                'More sources (${repeated.length})',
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

  String? _settingHint(RuntimeFieldSpec spec) {
    final p = spec.path;
    if (_managed(p)) {
      return p.first == 'tun'
          ? t('请在网络设置中修改。', 'Change this in Network settings.')
          : t('由应用自动管理。', 'Managed by the app.');
    }
    if (spec.accountType != null) return spec.accountNotice(t);
    if (spec.tuicDisableSni) return spec.decoderNote(t);
    if (spec.decoder && p.last == 'skip-cert-verify') {
      return t(
        '跳过验证后，无法确认服务器身份。',
        'Skipping verification leaves the server identity unchecked.',
      );
    }
    if (spec.packetNotice(t) case final note?) return note;
    if (spec.datagramType != null) return spec.decoderNote(t);
    return switch (p) {
      ['allow-lan'] => t(
        '同一网络中的其他设备也能使用你的代理。',
        'Other devices on your network can use this proxy.',
      ),
      ['external-controller'] => t(
        '其他应用也能访问本机端口，建议设置控制器密钥。',
        'Other apps can access this port. Set a controller secret.',
      ),
      ['external-doh-server'] => t(
        '控制器密钥无法保护这个 DNS 接口。',
        'The controller secret does not protect this DNS endpoint.',
      ),
      ['secret'] => t(
        '用于验证连接本机控制器的应用。',
        'Authenticates apps connecting to the local controller.',
      ),
      ['dns', 'ipv6']
          when (draft.global
                  ? draft.values['ipv6']
                  : projection.nextDns?.core) ==
              false =>
        t(
          '请先开启 IPv6，否则这里的设置不会生效。',
          'Turn on IPv6 for this setting to take effect.',
        ),
      ['dns', 'listen'] => t(
        '监听所有地址可能让其他设备使用你的 DNS 服务。',
        'Listening on all addresses may expose DNS to other devices.',
      ),
      ['keep-alive-interval'] ||
      ['keep-alive-idle'] ||
      ['disable-keep-alive'] => t(
        'Android 始终关闭 TCP 保活，只保留你的设置。',
        'Android keeps TCP keep-alive off and stores your preference.',
      ),
      ['ntp', 'write-to-system'] => t(
        '修改设备时间需要系统权限。',
        'Changing device time requires system privileges.',
      ),
      ['ntp', 'interval'] => t(
        '设为 0 时停止自动校时。',
        'Set to 0 to stop automatic time sync.',
      ),
      ['geo-auto-update'] || ['geo-update-interval'] => t(
        'Android 上的自动更新周期在资源页设置。',
        'On Android, set the update schedule in Resources.',
      ),
      ['global-client-fingerprint'] ||
      ['clash-for-android', ...] ||
      ['iptables', ...] => _reason(p),
      _ => null,
    };
  }

  String _switchLabel(List<String> p) => switch (p) {
    ['ipv6'] => t('允许 IPv6 连接', 'Allow IPv6 connections'),
    ['disable-keep-alive'] => t('禁用保活', 'Disable keep-alive'),
    ['experimental', 'quic-go-disable-gso'] => t(
      '禁用分段卸载',
      'Disable segmentation offload',
    ),
    ['experimental', 'quic-go-disable-ecn'] => t(
      '禁用拥塞通知',
      'Disable congestion notification',
    ),
    [..., 'disable-sni'] => t('不发送服务器名称', 'Omit the server name'),
    [..., 'skip-cert-verify'] => t('允许未验证的证书', 'Allow unverified certificates'),
    ['dns', 'ipv6'] => t('允许返回 IPv6 地址', 'Return IPv6 addresses'),
    ['dns', 'enable'] => t('使用自定义 DNS 服务器', 'Use custom DNS servers'),
    ['tcp-concurrent'] => t('同时尝试多个地址', 'Try multiple addresses at once'),
    ['unified-delay'] => t('使用相同方式测试延迟', 'Use the same test for all proxies'),
    ['etag-support'] => t('资源未更新时沿用缓存', 'Reuse unchanged downloads'),
    ['ntp', 'enable'] => t('定期与时间服务器同步', 'Sync with a time server'),
    ['sniffer', 'enable'] => t('从连接中识别目标域名', 'Detect hostnames from traffic'),
    ['experimental', 'dialer-ip4p-convert'] => t(
      '从 IPv6 地址提取 IPv4 地址和端口',
      'Extract IPv4 addresses and ports from IPv6',
    ),
    _ => t('启用', 'Enable'),
  };

  Widget _fieldDetails(List<String> p, String? hint) {
    final reading = draft.global ? null : _reading(p);
    final reason = draft.global ? null : _reason(p);
    final notice = reading == null ? null : _notice(p, reading, _edited(p));
    final style = context.typography.supporting.copyWith(
      color: colors.textSecondary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text(_displayPath(p).join(' / '), style: style),
        const SizedBox(height: 8),
        if (reading == null)
          Text(
            t(
              '所有订阅 · ${_detailValue(p, draft.values)}',
              'All profiles · ${_detailValue(p, draft.values)}',
            ),
            style: context.typography.rowTitle,
          )
        else ...[
          Text(
            reading.evidence == RuntimeEvidence.expected
                ? t(
                    '已保存设置 · ${_detailValue(p, draft.initial)}',
                    'Saved setting · ${_detailValue(p, draft.initial)}',
                  )
                : '${_evidence(reading.evidence)}   ${_readingText(p, reading)}',
            style: context.typography.rowTitle,
          ),
          if (stale || snapshot!.status == InspectionStatus.stale)
            Text(
              t('暂时无法确认当前状态', 'Current status is unavailable'),
              style: style,
            ),
          if (notice != null && notice != hint) Text(notice, style: style),
          Text(
            [
              t('来源 · ${_origin(p)}', 'Source · ${_origin(p)}'),
              if (reason != null && reason != hint) reason,
            ].join(' · '),
            style: style,
          ),
          if (projection
              .compare(p, readback)
              .reasons
              .contains(RuntimeDifference.noBaseline))
            Text(
              t('只有读数，缺少可比基准。', 'Reading only. No comparable baseline.'),
              style: style,
            ),
        ],
        const SizedBox(height: 12),
        _sourceSteps(p),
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
    final key = jsonEncode(p);
    final inherited = correspondingPath(draft.values, draft.inherited, p);
    final reset = draft.resetAll || draft.resetKeys.contains(key);
    final owns =
        !reset &&
        (draft.existing.containsKey(key) ||
            fieldOrigin(draft.document, draft.values, p) ==
                (draft.global ? FieldOrigin.global : FieldOrigin.local));
    final canReset =
        !list &&
        inherited != null &&
        (owns ||
            projection.pinned.contains(key) ||
            _edited(p) &&
                (!reset ||
                    !deepConfigEquals(
                      value,
                      valueAt(draft.inherited, inherited),
                    ) ||
                    containsPath(draft.values, p) !=
                        containsPath(draft.inherited, inherited)));
    final followsGlobal =
        !draft.global &&
        globalFor(draft.store, draft.document.input.scope).containsKey(key);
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
    var details = false;
    final detailStart = GlobalKey();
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
          final hint = _settingHint(spec);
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
                constraints: const BoxConstraints(minWidth: 324, maxWidth: 324),
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                titlePadding: const EdgeInsets.fromLTRB(20, 22, 20, 17),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                actionsPadding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                title: Text(
                  adding
                      ? t('添加${_title(p)}', 'Add ${_title(p)}')
                      : _disabledFeature(p) ?? _contextName(p),
                  textAlign: TextAlign.center,
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hint != null)
                      Text(
                        hint,
                        style: context.typography.supporting.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    if (locked)
                      Text(
                        t(
                          '当前设置 · ${_settingValue(p, value)}',
                          'Setting · ${_settingValue(p, value)}',
                        ),
                        style: context.typography.rowTitle,
                      )
                    else ...[
                      control.build(
                        c,
                        redraw,
                        simple: true,
                        switchLabel: _switchLabel(p),
                        negativeFlag: _disabledFeature(p) != null,
                      ),
                      if (!adding && canReset)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            key: const ValueKey('runtime-field-reset'),
                            onPressed: () => Navigator.pop(c, ('reset', null)),
                            child: Text(
                              followsGlobal
                                  ? t(
                                      '跟随所有订阅设置 · ${_detailValue(p, draft.inherited)}',
                                      'Use global setting · ${_detailValue(p, draft.inherited)}',
                                    )
                                  : t(
                                      '恢复跟随 · ${_detailValue(p, draft.inherited)}',
                                      'Inherit · ${_detailValue(p, draft.inherited)}',
                                    ),
                            ),
                          ),
                        ),
                      if (!adding && list && container.length > 1)
                        Wrap(
                          children: [
                            if (int.parse(name) > 0)
                              TextButton(
                                onPressed: () => Navigator.pop(c, ('move', -1)),
                                child: Text(t('上移', 'Move up')),
                              ),
                            if (int.parse(name) + 1 < container.length)
                              TextButton(
                                onPressed: () => Navigator.pop(c, ('move', 1)),
                                child: Text(t('下移', 'Move down')),
                              ),
                          ],
                        ),
                    ],
                    if (details) ...[
                      KeyedSubtree(
                        key: detailStart,
                        child: _fieldDetails(p, hint),
                      ),
                      if (!locked && canPin) ...[
                        Text(
                          t(
                            '固定后不再跟随来源更新。',
                            'Keep this value even when the source changes.',
                          ),
                          style: context.typography.supporting,
                        ),
                        TextButton(
                          key: const ValueKey('runtime-field-pin'),
                          onPressed: () => Navigator.pop(c, ('pin', null)),
                          child: Text(
                            t(
                              '固定原值 · ${_detailValue(p, draft.values)}',
                              'Pin original · ${_detailValue(p, draft.values)}',
                            ),
                          ),
                        ),
                      ],
                      if (!locked &&
                          (list ||
                              container is Map && container.containsKey(name)))
                        TextButton(
                          key: const ValueKey('runtime-field-delete'),
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(c).colorScheme.error,
                          ),
                          onPressed: () => Navigator.pop(c, ('remove', null)),
                          child: Text(t('删除此项', 'Delete item')),
                        ),
                    ],
                  ],
                ),
                actionsAlignment: adding
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.spaceBetween,
                actions: [
                  if (!adding)
                    TextButton(
                      key: const ValueKey('runtime-field-details'),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                      ),
                      onPressed: () {
                        FocusScope.of(c).unfocus();
                        redraw(() => details = !details);
                        if (details) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (detailStart.currentContext case final target?) {
                              Scrollable.ensureVisible(
                                target,
                                alignmentPolicy: ScrollPositionAlignmentPolicy
                                    .keepVisibleAtEnd,
                              );
                            }
                          });
                        }
                      },
                      child: Text(
                        details ? t('收起', 'Less') : t('详情', 'Details'),
                      ),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: Text(locked ? t('关闭', 'Close') : t('取消', 'Cancel')),
                  ),
                  if (!locked)
                    FilledButton(
                      key: const ValueKey('runtime-field-confirm'),
                      onPressed: control.ready ? finish : null,
                      child: Text(t('确定', 'OK')),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
    if (choice == null || !_current(origin, scope)) return;
    // Confirming an unchanged value must not clear an explicit pin.
    if (choice.$1 == 'set' &&
        containsPath(draft.values, p) &&
        deepConfigEquals(value, choice.$2) &&
        value is! List &&
        value is! Map) {
      return;
    }
    if (choice.$1 == 'remove' &&
        (!await _confirm(
              t('删除此项？', 'Delete item?'),
              list
                  ? t(
                      '保存后将从列表中删除此项。',
                      'Saving removes this item from the list.',
                    )
                  : t(
                      '保存后将删除此设置，可能改用默认值。',
                      'Saving removes this setting. A default may apply.',
                    ),
              t('删除', 'Delete'),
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
