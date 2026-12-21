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
};
const _options = {
  'mode': ['rule', 'global', 'direct'],
  'log-level': ['silent', 'error', 'warning', 'info', 'debug'],
  'geodata-loader': ['memconservative', 'standard'],
  'find-process-mode': ['strict', 'always', 'off'],
  'dns/enhanced-mode': ['fake-ip', 'redir-host', 'normal'],
  'external-controller': ['', '127.0.0.1:9090'],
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

bool _secret(List<String> p) => p.any(
  (key) => RegExp(
    'global-ua|secret|pass(word)?|token|auth|uuid|key|url|header|certificate|cookie|ss-config|vmess-config|private',
    caseSensitive: false,
  ).hasMatch(key),
);

extension _RuntimeFields on _RuntimeViewState {
  String _summary(List<String> p, dynamic v) {
    if (v == null) return '—';
    if (v is Map || v is List) return '${v.length} ${t('项', 'items')}';
    if (v is bool) return v ? t('开启', 'On') : t('关闭', 'Off');
    if (v == '') return t('空', 'Empty');
    if (_secret(p) || v.toString().contains('://')) return '••••••';
    return v.toString();
  }

  String _schemaPath(List<String> p) {
    final segments = <String>[];
    for (final key in p) {
      final wildcard = [...segments, '*'].join('/');
      segments.add(runtimeSchema.containsKey(wildcard) ? '*' : key);
    }
    final combined = segments.join('/');
    return combined.replaceFirst('proxy-providers/*/payload/*', 'proxies/*');
  }

  Map<String, String> get _fields => runtimeSchema[_schemaPath(path)] ?? {};
  String _label(String key) => t(_names[key] ?? key, key);
  String _title(List<String> p) {
    if (p.length == 1 && p.first == 'ipv6') return t('内核 IPv6', 'Core IPv6');
    if (deepConfigEquals(p, dnsIpv6Path)) return 'DNS IPv6';
    return _label(p.last);
  }

  String _evidence(RuntimeEvidence value) => switch (value) {
    RuntimeEvidence.live => t('内核运行', 'Live'),
    RuntimeEvidence.parsed => t('内核解析', 'Parsed'),
    RuntimeEvidence.expected => t('预计提交', 'Expected'),
  };

  String _readingText(List<String> p, RuntimeFieldReading reading) {
    if (reading.value != null) return _summary(p, reading.value);
    return containsPath(projection.saved, p) ? 'null' : t('未设置', 'Not set');
  }

  bool _edited(List<String> p) =>
      containsPath(draft.initial, p) != containsPath(draft.values, p) ||
      !deepConfigEquals(valueAt(draft.initial, p), valueAt(draft.values, p));

  String? _notice(List<String> p, RuntimeFieldReading reading, bool edited) {
    final lines = <String>[];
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
        !deepConfigEquals(request, valueAt(projection.proposedIntent, p))) {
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
        final next = _summary(p, valueAt(projection.proposed, p));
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

  String _origin(List<String> p) {
    final key = jsonEncode(p);
    final doc = draft.document;
    if (platformField(p, draft.values)) return t('平台约束', 'Managed');
    if (doc.conflicts.contains(key)) return t('已跳过', 'Skipped');
    if (draft.existing.containsKey(key)) {
      return draft.global ? t('全局', 'Global') : t('单独覆写', 'Local');
    }
    if (!draft.global && editsIn(draft.store, globalScope).containsKey(key)) {
      return t('全局', 'Global');
    }
    if (p.length == 1 &&
        {'allow-lan', 'external-controller'}.contains(p.first)) {
      return t('安全默认', 'Safety default');
    }
    if (p.length == 1 && p.first == 'mixed-port' && doc.automaticPort) {
      return t('应用补全', 'App');
    }
    if (!containsPath(doc.inherited, p)) return t('未设置', 'Unset');
    if (doc.input.parts == null) return t('来源未知', 'Unknown');
    final raw = valueAt(doc.input.parts!.source, p);
    final normal = valueAt(doc.input.parts!.normalized, p);
    final supplied = valueAt(doc.inherited, p);
    if (deepConfigEquals(raw, supplied) &&
        containsPath(doc.input.parts!.source, p)) {
      return t('订阅', 'Profile');
    }
    if (deepConfigEquals(normal, supplied) &&
        containsPath(doc.input.parts!.normalized, p)) {
      return !containsPath(doc.input.parts!.source, p)
          ? t('内核默认', 'Core default')
          : t('内核规范化', 'Normalized');
    }
    return doc.input.script ? t('脚本或应用', 'Script or app') : t('应用补全', 'App');
  }

  List<Object> _rows() {
    final data = valueAt(draft.values, path);
    final result = <Object>[];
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
              ...?runtimeSchema[_schemaPath(p)]?.keys,
            });
          } else if (value is List) {
            for (int i = 0; i < value.length; i++) {
              final element = value[i];
              if (element is Map) {
                scan([...p, '$i'], element.keys.cast<String>());
              }
            }
          }
        }
      }

      scan(path, keys);
      return result;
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
      result.add(path.isEmpty ? t('更多内核选项', 'More options') : path.join(' / '));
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
                child: Text('›  ${_label(path[i])}'),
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
    final k = p.last;
    final parent = valueAt(draft.values, p.take(p.length - 1));
    final value = valueAt(draft.values, p);
    final nested = value is Map || value is List;
    final locked = platformField(p, draft.values);
    final edited = _edited(p);
    final label = parent is List && value is Map && value['name'] is String
        ? value['name'] as String
        : _title(p);
    // Ordered collections retain the editor's identity and order. A positional
    // match across snapshots could attribute a value to a different node.
    final positional = p.any((part) => int.tryParse(part) != null);
    final showReading = !nested && !positional;
    final reading = projection.field(p, readback);
    final notice = showReading ? _notice(p, reading, edited) : null;
    final summary = parent is List && value is! Map
        ? _summary(p, value)
        : label;
    final right = parent is List && value is! Map
        ? ''
        : showReading
        ? _readingText(p, reading)
        : _summary(p, value);
    final small = [
      if (query.isNotEmpty)
        p.join('.')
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
    final origin = draft;
    final scope = origin.scope;
    final parent = valueAt(draft.values, path);
    String? key;
    if (parent is List) {
      key = '${parent.length}';
    } else if (parent is Map) {
      final text = TextEditingController();
      key = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('新字段', 'New field')),
          content: TextField(
            controller: text,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'YAML key'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('取消', 'Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, text.text.trim()),
              child: Text(t('下一步', 'Next')),
            ),
          ],
        ),
      );
      if (!mounted || key == null || key.isEmpty) return;
      if (parent.containsKey(key)) {
        _message(t('此字段已存在', 'Key already exists'));
        return;
      }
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
    final schema =
        runtimeSchema[_schemaPath(p.sublist(0, p.length - 1))]?[name];
    final options = _options[p.join('/')];
    final locked = platformField(p, draft.values);
    final list = container is List;
    final before = draft.document.input.parts;
    final details = <String, dynamic>{
      if (before != null) t('订阅原始值', 'Source'): before.source,
      if (before != null) t('规范化', 'Normalized'): before.normalized,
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
    final reading = projection.field(p, readback);
    final notice = _notice(p, reading, _edited(p));
    var kind = switch (value) {
      bool _ => 'bool',
      int _ => 'int',
      num _ => 'number',
      Map _ => 'map',
      List _ => 'list',
      String _ => 'string',
      null when containsPath(draft.values, p) => 'null',
      _ =>
        schema == null || schema == 'any'
            ? (_schemaPath(p).endsWith('/*') ? 'map' : 'string')
            : schema,
    };
    bool? flag = value is bool ? value : null;
    var hidden = _secret(p);
    final controller = TextEditingController(
      text: value == null || value is List || value is Map
          ? ''
          : value.toString(),
    );
    String? error;
    final choice = await showDialog<(String, dynamic)>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, redraw) {
          void finish() {
            final text = controller.text;
            final dynamic parsed = switch (kind) {
              'bool' => flag,
              'int' => int.tryParse(text),
              'number' => double.tryParse(text),
              'list' => value is List ? value : <dynamic>[],
              'map' => value is Map ? value : <String, dynamic>{},
              'null' => null,
              _ => text,
            };
            if (kind != 'null' && parsed == null ||
                parsed is num && !parsed.isFinite) {
              redraw(() => error = t('请输入有效数字', 'Enter a valid number'));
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
                Text(p.join(' / '), style: context.typography.supporting),
                if (!adding) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${_evidence(reading.evidence)}   ${_readingText(p, reading)}',
                    style: context.typography.rowTitle,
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
                      for (final e in details.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            '${e.key}   ${_summary(p, valueAt(e.value, p))}',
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
                  if (options != null)
                    DropdownButton<String>(
                      isExpanded: true,
                      value: options.contains(controller.text)
                          ? controller.text
                          : null,
                      items: [
                        for (final v in options)
                          DropdownMenuItem(
                            value: v,
                            child: Text(v.isEmpty ? t('关闭', 'Off') : v),
                          ),
                      ],
                      onChanged: (v) => redraw(() => controller.text = v ?? ''),
                    )
                  else ...[
                    if (adding ||
                        value == null ||
                        schema == null ||
                        schema == 'any')
                      DropdownButton<String>(
                        isExpanded: true,
                        value: kind,
                        items: [
                          for (final e in {
                            'string': t('文本', 'String'),
                            'bool': t('开关', 'Boolean'),
                            'int': t('整数', 'Integer'),
                            'number': t('小数', 'Number'),
                            'list': t('列表', 'List'),
                            'map': t('对象', 'Map'),
                            'null': 'null',
                          }.entries)
                            DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                        ],
                        onChanged: (v) => redraw(() => kind = v ?? kind),
                      ),
                    if (kind == 'bool' && value is! bool)
                      DropdownButton<bool>(
                        isExpanded: true,
                        value: flag,
                        hint: Text(t('请选择开或关', 'Choose on or off')),
                        items: [
                          DropdownMenuItem(
                            value: true,
                            child: Text(t('开启', 'On')),
                          ),
                          DropdownMenuItem(
                            value: false,
                            child: Text(t('关闭', 'Off')),
                          ),
                        ],
                        onChanged: (v) => redraw(() => flag = v),
                      )
                    else if (kind == 'bool')
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          flag == true ? t('开启', 'On') : t('关闭', 'Off'),
                        ),
                        value: flag!,
                        onChanged: (v) => redraw(() => flag = v),
                      )
                    else if (!{'list', 'map', 'null'}.contains(kind))
                      TextField(
                        controller: controller,
                        obscureText: hidden,
                        enableSuggestions: false,
                        autocorrect: false,
                        decoration: InputDecoration(
                          errorText: error,
                          suffixIcon: _secret(p)
                              ? IconButton(
                                  icon: SlIcon(
                                    hidden
                                        ? SurgeIcons.visibility
                                        : SurgeIcons.visibilityOff,
                                  ),
                                  onPressed: () =>
                                      redraw(() => hidden = !hidden),
                                )
                              : null,
                        ),
                      ),
                  ],
                  if (!adding)
                    Wrap(
                      children: [
                        if (!list)
                          TextButton(
                            onPressed: () => Navigator.pop(c, ('reset', null)),
                            child: Text(t('恢复继承', 'Inherit')),
                          ),
                        if (list) ...[
                          if (int.parse(name) > 0)
                            TextButton(
                              onPressed: () => Navigator.pop(c, ('move', -1)),
                              child: Text(t('上移', 'Up')),
                            ),
                          if (int.parse(name) + 1 < container.length)
                            TextButton(
                              onPressed: () => Navigator.pop(c, ('move', 1)),
                              child: Text(t('下移', 'Down')),
                            ),
                        ],
                        if (list ||
                            container is Map && container.containsKey(name))
                          TextButton(
                            onPressed: () => Navigator.pop(c, ('remove', null)),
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
                  onPressed: kind == 'bool' && flag == null ? null : finish,
                  child: Text(t('写入草稿', 'Apply to draft')),
                ),
            ],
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
          draft.update(p, choice.$2);
      }
    });
    if (choice.$1 == 'set' && (choice.$2 is Map || choice.$2 is List)) _open(p);
  }
}
