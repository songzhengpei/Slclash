part of 'runtime_view.dart';

enum RuntimeSection {
  network('网络与 VPN', 'Network & VPN'),
  dns('DNS', 'DNS'),
  ports('端口与局域网', 'Ports & LAN'),
  nodes('节点', 'Nodes'),
  groups('策略组', 'Proxy groups'),
  rules('规则', 'Rules'),
  advanced('高级设置', 'Advanced'),
  edits('我的修改', 'My changes');

  const RuntimeSection(this.zh, this.en);
  final String zh, en;
}

// One owner for every top-level key. Unknown extensions remain available in
// Advanced and the complete editor. Opening a category never fills a draft.
const runtimeSectionKeys = <RuntimeSection, List<String>>{
  RuntimeSection.network: [
    'ipv6',
    'tun',
    'sniffer',
    'interface-name',
    'routing-mark',
    'iptables',
  ],
  RuntimeSection.dns: ['dns', 'hosts', 'clash-for-android'],
  RuntimeSection.ports: [
    'mixed-port',
    'port',
    'socks-port',
    'redir-port',
    'tproxy-port',
    'allow-lan',
    'bind-address',
    'lan-allowed-ips',
    'lan-disallowed-ips',
    'authentication',
    'skip-auth-prefixes',
    'listeners',
    'tunnels',
    'tuic-server',
    'ss-config',
    'vmess-config',
    'inbound-tfo',
    'inbound-mptcp',
  ],
  RuntimeSection.nodes: ['proxies', 'proxy-providers', 'unified-delay'],
  RuntimeSection.groups: ['proxy-groups'],
  RuntimeSection.rules: [
    'mode',
    'rules',
    'rule-providers',
    'sub-rules',
    'find-process-mode',
  ],
  RuntimeSection.advanced: [
    'log-level',
    'profile',
    'tcp-concurrent',
    'disable-keep-alive',
    'keep-alive-idle',
    'keep-alive-interval',
    'global-ua',
    'global-client-fingerprint',
    'ntp',
    'geodata-mode',
    'geodata-loader',
    'geo-auto-update',
    'geo-update-interval',
    'geosite-matcher',
    'geox-url',
    'etag-support',
    'external-controller',
    'external-controller-tls',
    'external-controller-unix',
    'external-controller-pipe',
    'external-controller-routing-mark',
    'external-controller-cors',
    'external-doh-server',
    'secret',
    'tls',
    'external-ui',
    'external-ui-name',
    'external-ui-url',
    'experimental',
  ],
};

extension _SectionContent on _RuntimeViewState {
  String get _pageTitle {
    if (path.isNotEmpty && snapshot != null) {
      return path.length == 1 && path.first == 'dns'
          ? 'DNS'
          : _contextName(path);
    }
    if (filter != RuntimeFilter.all) return _filterLabel(filter);
    if (fieldsOpen) return t('全部设置', 'All settings');
    if (widget.section case final section?) return t(section.zh, section.en);
    return t('订阅设置', 'Profile settings');
  }

  Widget _shortcut(
    IconData icon,
    String title,
    VoidCallback action, [
    String value = '',
  ]) => SurgeListSurface(
    child: RuntimeTaskRow(
      icon: icon,
      title: title,
      value: value,
      onTap: action,
    ),
  );

  Future<void> _external(Widget page) async {
    // Legacy device preferences use their own save path. Never combine those
    // side effects with an unreviewed profile edit.
    if (busy || !await _discard() || !mounted) return;
    if (dirty) _update(() => draft.switchScope(draft.global));
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (mounted && widget.preview == null && !busy && !dirty) await _load();
  }

  String get _deviceSettingLabel => t(
    '所有订阅共用 · 单独保存',
    'All profiles · Saved separately',
  );

  Widget? get _standalone => switch (widget.section) {
    RuntimeSection.network => _shortcut(
      SurgeIcons.vpn,
      t('手机 VPN 与智能暂停', 'VPN & smart pause'),
      () => _external(const DeviceNetworkPage()),
    ),
    RuntimeSection.nodes => const SurgeListSurface(child: TestUrlItem()),
    RuntimeSection.dns => const SurgeListSurface(child: AppendSystemDNSItem()),
    _ => null,
  };

  List<Object> _sectionRows(RuntimeSection section) {
    final rows = <Object>[];
    void group(
      String zh,
      String en,
      Iterable<String> keys, [
      List<String> base = const [],
    ]) {
      final fields = [
        for (final key in keys) [...base, key],
      ];
      if (fields.isNotEmpty) rows.addAll([t(zh, en), ...fields]);
    }

    void link(Widget child) => rows.add(
      Padding(padding: const EdgeInsets.only(top: 10), child: child),
    );
    final keys = runtimeSectionKeys[section] ?? const [];
    final values = draft.values;
    switch (section) {
      case RuntimeSection.dns:
        final dns = values['dns'];
        if (dns is Map) {
          final available = <String>{
            ...dns.keys.cast<String>(),
            ...runtimeSuggestedFields(values, ['dns']),
          };
          void dnsRows(String zh, String en, List<String> names) =>
              group(zh, en, names.where(available.remove), ['dns']);
          dnsRows('常用', 'General', [
            'enable',
            'enhanced-mode',
            'ipv6',
            'nameserver',
            'fallback',
            'default-nameserver',
          ]);
          dnsRows('按连接方式选择', 'By connection', [
            'direct-nameserver',
            'proxy-server-nameserver',
            'nameserver-policy',
            'proxy-server-nameserver-policy',
            'direct-nameserver-follow-policy',
            'respect-rules',
          ]);
          dnsRows('地址与过滤', 'Addresses & filters', [
            'use-hosts',
            'use-system-hosts',
            'fake-ip-range',
            'fake-ip-range6',
            'fake-ip-filter',
            'fake-ip-filter-mode',
            'fake-ip-ttl',
            'fallback-filter',
          ]);
          group('更多 DNS 设置', 'More DNS settings', available, ['dns']);
        } else {
          group('DNS', 'DNS', ['dns']);
        }
        group('本地解析', 'Local lookup', keys.skip(1));
        if (!draft.global && widget.preview == null) {
          rows.add(_deviceSettingLabel);
          link(_standalone!);
        }
        if (!draft.global) {
          link(
            _shortcut(
              SurgeIcons.dns,
              t('应用的 DNS 预设', 'App DNS presets'),
              () => _external(const DnsSettingsPage()),
            ),
          );
        }
      case RuntimeSection.network:
        if (!draft.global) {
          rows.add(t('这台手机', 'This device'));
          link(_standalone!);
          link(
            _shortcut(
              SurgeIcons.network,
              t('VPN 连接详情', 'VPN details'),
              _vpn,
              _vpnStatus,
            ),
          );
        }
        group('连接设置', 'Connection', keys.take(3));
        group('高级网络选项', 'Advanced networking', keys.skip(3));
      case RuntimeSection.ports:
        group('代理端口', 'Proxy ports', keys.take(5));
        if (!draft.global) {
          link(
            _shortcut(
              SurgeIcons.localNetwork,
              t('检查端口', 'Check ports'),
              _ports,
            ),
          );
        }
        group('局域网访问', 'LAN access', keys.skip(5).take(6));
        group('其他入站连接', 'Other inbound connections', keys.skip(11));
      case RuntimeSection.nodes:
        group('节点与来源', 'Nodes & sources', keys.take(2));
        group('测速', 'Latency testing', keys.skip(2));
        if (!draft.global && widget.preview == null) {
          rows.add(_deviceSettingLabel);
          link(_standalone!);
        }
      case RuntimeSection.groups:
        final list = values['proxy-groups'];
        if (list is List && list.isNotEmpty) {
          rows.add(t('选择策略组', 'Choose a group'));
          for (var i = 0; i < list.length; i++) {
            rows.add(['proxy-groups', '$i']);
          }
          link(
            _shortcut(
              SurgeIcons.list,
              t('管理与排序', 'Manage & reorder'),
              () => _open(['proxy-groups']),
            ),
          );
        } else {
          group('策略组', 'Proxy groups', keys);
        }
      case RuntimeSection.rules:
        group('分流', 'Routing', keys.take(1));
        link(SurgeListSurface(child: _outbound()));
        group('规则与来源', 'Rules & sources', keys.skip(1));
      case RuntimeSection.advanced:
        group('常用', 'General', keys.take(3));
        group('连接与时间', 'Connections & time', keys.skip(3).take(6));
        group('地理数据', 'Location data', keys.skip(9).take(7));
        group('远程管理', 'Remote access', keys.skip(16).take(12));
        group('其他', 'Other', [
          ...keys.skip(28),
          ...values.keys.where(
            (k) => !runtimeSectionKeys.values.any((list) => list.contains(k)),
          ),
        ]);
        link(
          _shortcut(
            SurgeIcons.list,
            t('全部设置', 'All settings'),
            () => _showFields(RuntimeFilter.all),
          ),
        );
      case RuntimeSection.edits:
        throw StateError('Changes are filtered by scope');
    }
    return rows;
  }
}
