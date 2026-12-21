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

final _credential = RegExp(
  r'global-ua|tls-auth|tls-crypt|^obfs$|secret|password|^pass$|token|^auth(-str)?$|^authentication$|uuid|key|url|header|certificate|cookie|ss-config|vmess-config|private|psk|username|^users$|^cert$|^ca$|override-expr',
  caseSensitive: false,
);

bool _secret(List<String> p) => p.any(_credential.hasMatch);

extension _RuntimeFields on _RuntimeViewState {
  List<String> _displayPath(List<String> p) {
    final result = [...p];
    for (int i = 0; i < result.length; i++) {
      if (result[i].contains('://')) {
        result[i] = '••••••';
      } else if (i > 0 && p[i - 1] == 'users') {
        final users = valueAt(draft.values, p.take(i));
        if (users is Map) {
          final index = users.keys.toList().indexOf(p[i]);
          result[i] = index < 0 ? '••••••' : '#${index + 1}';
        }
      }
    }
    return result;
  }

  bool _managed(List<String> p) {
    for (int i = 1; i <= p.length; i++) {
      if (platformField(p.sublist(0, i), draft.values)) return true;
    }
    return false;
  }

  String _summary(List<String> p, dynamic v) {
    if (v == null) return '—';
    if (v is Map || v is List) return '${v.length} ${t('项', 'items')}';
    if (v is bool) return v ? t('开启', 'On') : t('关闭', 'Off');
    if (v == '') return t('空', 'Empty');
    if (_secret(p) || v.toString().contains('://')) return '••••••';
    if (v is num && p.isNotEmpty) {
      final unit = RuntimeFieldSpec(draft.values, p).unit;
      if (unit != null) return '$v $unit';
    }
    return v.toString();
  }

  Map<String, String> get _fields => runtimeFieldsFor(draft.values, path);
  String _label(String key) => t(_names[key] ?? key, key);
  String _title(List<String> p) {
    final display = _displayPath(p).last;
    if (display != p.last) return display;
    if (p.length == 1 && p.first == 'ipv6') return t('内核 IPv6', 'Core IPv6');
    if (deepConfigEquals(p, dnsIpv6Path)) return 'DNS IPv6';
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
    RuntimeEvidence.live => t('内核运行', 'Live'),
    RuntimeEvidence.parsed => t('内核解析', 'Parsed'),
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
    final lines = <String>[];
    if (p.length == 1 &&
        {'keep-alive-interval', 'keep-alive-idle'}.contains(p.first)) {
      const disabled = ['disable-keep-alive'];
      final flag = projection.field(disabled, readback);
      if (flag.value == true) {
        lines.add(
          flag.evidence == RuntimeEvidence.live
              ? t(
                  '当前已禁用保活，保留秒数设置。',
                  'Keep-alive is disabled. Timings are retained.',
                )
              : t('配置预计禁用保活。', 'Keep-alive is expected to be disabled.'),
        );
      }
      if (dirty && projection.changed(disabled)) {
        lines.add(
          valueAt(projection.proposed, disabled) == true
              ? t('保存后预计禁用保活。', 'Saving would disable keep-alive.')
              : t('保存后预计启用保活。', 'Saving would enable keep-alive.'),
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
    if (reading.evidence != RuntimeEvidence.expected &&
        !deepConfigEquals(valueAt(projection.saved, p), reading.value)) {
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
    if (edited) {
      final value = _summary(p, request);
      lines.add(t('草稿设置为$value', 'Draft setting $value'));
    }
    if (dirty && (edited || projection.changed(p))) {
      if (projection.proposed == null) {
        lines.add(t('草稿暂时无法合成', 'Draft cannot be resolved yet'));
      } else {
        final next = _detailValue(p, projection.proposed);
        lines.add(t('保存后预计$next', 'Expected after save $next'));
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
      return t(
        '从 7890 起避让配置内已占用的端口。',
        'Starts at 7890 and skips configured ports.',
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
      return _prioritize(_filteredRows());
    }
    final keys = <String>{
      if (data is Map) ...data.keys.cast<String>(),
      if (data is List)
        for (int i = 0; i < data.length; i++) '$i',
      if (data is Map) ..._fields.keys,
    };
    if (query.isNotEmpty) {
      void scan(List<String> base, Iterable<String> names) {
        for (final k in names) {
          final p = [...base, k];
          final value = valueAt(draft.values, p);
          if (('${p.join('.')} ${_names[k] ?? ''}').toLowerCase().contains(
            query,
          )) {
            result.add(p);
          } else if (value is Map) {
            scan(p, {
              ...value.keys.cast<String>(),
              ...runtimeFieldsFor(draft.values, p).keys,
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
            scan(p, runtimeFieldsFor(draft.values, p).keys);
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
    final parent = valueAt(draft.values, p.take(p.length - 1));
    final value = valueAt(draft.values, p);
    final nested = value is Map || value is List;
    final locked = _managed(p);
    final edited = _edited(p);
    final label =
        !_secret(p) && parent is List && value is Map && value['name'] is String
        ? value['name'] as String
        : _title(p);
    // Ordered collections retain the editor's identity and order. A positional
    // match across snapshots could attribute a value to a different node.
    final positional = p.any((part) => int.tryParse(part) != null);
    final showReading = !nested && !positional;
    final reading = _reading(p);
    final notice = showReading ? _notice(p, reading, edited) : null;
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
      if (query.isNotEmpty || path.isEmpty && filter != RuntimeFilter.all)
        _displayPath(p).join('.')
      else if (parent is List)
        '#${int.parse(k) + 1}'
      else if (label != k)
        k,
      if (showReading && reading.value != null)
        reading.evidence == RuntimeEvidence.expected
            ? t('预计', 'Expected')
            : _evidence(reading.evidence),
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
                      flex: right.length <= 8 ? 5 : 3,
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
                              maxLines: 2,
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

  Future<void> _edit(List<String> p, {bool adding = false}) async {
    final origin = draft;
    final scope = origin.scope;
    final container = valueAt(draft.values, p.take(p.length - 1));
    final value = valueAt(draft.values, p);
    final name = p.last;
    final spec = RuntimeFieldSpec(draft.values, p);
    final locked = _managed(p);
    final list = container is List;
    final before = draft.document.input.parts;
    final control = _RuntimeControl(spec, value, t);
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
          final details = <String, dynamic>{
            if (before != null) t('订阅原始值', 'Source'): before.source,
            if (containsPath(runtimeDefaults, p))
              t('内核缺省值', 'Core default'): runtimeDefaults,
            if (before != null) t('规范化', 'Normalized'): before.normalized,
            if (draft.document.input.scriptResult case final Document script)
              t('脚本处理后', 'Script result'): script,
            t('应用补全后', 'After app defaults'): draft.document.inherited,
            if (!draft.global) t('含全局覆写', 'With global edits'): draft.inherited,
            if (snapshot!.confirmed != null)
              t('上次提交', 'Submitted'): snapshot!.confirmed!.document?.submitted,
            t('预计提交', 'Expected submission'): projection.saved,
            if (dirty && projection.proposed != null)
              t('保存后预计', 'After save'): projection.proposed,
            if (valueAt(readback['parsed'], p) != null)
              t('内核解析', 'Parsed'): readback['parsed'],
            if (valueAt(readback['live'], p) != null)
              t('内核运行', 'Live'): readback['live'],
          };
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
                title: Text(_title(p)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _displayPath(p).join(' / '),
                      style: context.typography.supporting,
                    ),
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
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          t('来源与提交记录', 'Sources and submissions'),
                          style: context.typography.supporting,
                        ),
                        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            [_origin(p), ?_reason(p)].join(' · '),
                            style: context.typography.supporting,
                          ),
                          const SizedBox(height: 8),
                          if (valueAt(readback['parsedCounts'], p)
                              case final int count)
                            Text(
                              t('内核解析 · $count 项', 'Parsed · $count items'),
                              style: context.typography.supporting,
                            ),
                          for (final e in details.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '${e.key}   ${_detailValue(p, e.value)}',
                                style: context.typography.supporting,
                              ),
                            ),
                        ],
                      ),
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
                      if (!adding)
                        Wrap(
                          children: [
                            if (!list &&
                                correspondingPath(
                                      draft.values,
                                      draft.inherited,
                                      p,
                                    ) !=
                                    null)
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(c, ('reset', null)),
                                child: Text(t('恢复继承', 'Inherit')),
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
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(c, ('remove', null)),
                                child: Text(t('移除', 'Remove')),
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
    _update(() {
      switch (choice.$1) {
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
          if (!adding &&
              !list &&
              deepConfigEquals(choice.$2, value) &&
              containsPath(draft.initial, p)) {
            draft.pin(p);
          }
      }
    });
    if (choice.$1 == 'set' && (choice.$2 is Map || choice.$2 is List)) _open(p);
  }
}
