import 'package:fl_clash/services/mihomo_config/config_overrides.dart';

/// Public names for search and the structured override list, in display order.
const overrideLabels = <String, String>{
  'dns.enable': '启用 DNS',
  'dns.enhanced-mode': '解析模式',
  'dns.fake-ip-range': 'Fake-IP 网段',
  'dns.fake-ip-filter': 'Fake-IP 过滤',
  'dns.ipv6': 'IPv6 解析',
  'dns.nameserver': '默认 DNS',
  'dns.fallback': '备用 DNS',
  'dns.fallback-filter': '备用过滤策略',
  'dns.fallback-filter.geoip': '按 IP 所在地区过滤',
  'dns.fallback-filter.geoip-code': '地区代码',
  'dns.fallback-filter.geosite': '域名分类',
  'dns.fallback-filter.ipcidr': 'IP 网段',
  'dns.fallback-filter.domain': '过滤域名',
  'dns.default-nameserver': '基础 DNS',
  'dns.proxy-server-nameserver': '节点域名 DNS',
  'dns.nameserver-policy': '域名解析策略',
  'hosts': '自定义 Hosts',
  'dns.respect-rules': '遵循分流规则',
  'dns.prefer-h3': '优先 HTTP/3',
  'dns.use-hosts': '启用自定义 Hosts',
  'dns.use-system-hosts': '启用系统 Hosts',
  'networkProps.appendSystemDns': '追加系统 DNS',
  'vpnProps.enable': 'Android VPN 接管',
  'vpnProps.systemProxy': '系统代理',
  'vpnProps.allowBypass': '允许绕过',
  'networkProps.bypassDomain': '绕过域名',
  'vpnProps.smartAutoStop': '智能暂停',
  'vpnProps.ipv6': '手机 VPN IPv6 接管',
  'networkProps.routeMode': '路由模式',
  'tun.stack': 'TUN 协议栈',
  'ipv6': '代理 IPv6',
  'sniffer.enable': '流量嗅探',
  'VpnReceipt': 'VPN 连接状态',
  'mixed-port': '混合代理端口',
  'port': 'HTTP 端口',
  'socks-port': 'SOCKS 端口',
  'allow-lan': '允许局域网连接',
  'authentication': '局域网认证账号',
  'external-controller': '本地控制端口',
  'mode': '代理模式',
  'rules': '分流规则',
  'appSettingProps.testUrl': '测速链接',
  'unified-delay': '统一延迟',
  'tcp-concurrent': 'TCP 并发连接',
  'find-process-mode': '进程匹配模式',
  'log-level': '日志级别',
  'keep-alive-interval': '保活间隔',
  'geodata-loader': '地理数据加载器',
  'global-ua': '全局用户代理',
};

final _sensitive = RegExp(
  r'auth|secret|password|passwd|token|key|credential|uuid|cookie|header|username|private|psk',
  caseSensitive: false,
);

bool _containsCredential(dynamic value) => switch (value) {
  String() => !isSafeSharedDnsText(value),
  List() => value.any(_containsCredential),
  Map() => value.entries.any(
    (e) => _sensitive.hasMatch(e.key) || _containsCredential(e.key) || _containsCredential(e.value),
  ),
  _ => false,
};

String overridePreview(String key, dynamic value) {
  if (_sensitive.hasMatch(key) || _containsCredential(value)) return '••••••';
  return switch (value) {
    String() when value.contains('://') => '••••••',
    bool() => value ? '开启' : '关闭',
    List() => '${value.length} 项',
    Map() => '${value.length} 项',
    'fake-ip' => 'Fake-IP',
    'redir-host' => 'Redir-Host',
    'rule' when key == 'mode' => '规则',
    'global' when key == 'mode' => '全局',
    'direct' when key == 'mode' => '直连',
    null || '' => '未设置',
    _ => '$value',
  };
}
