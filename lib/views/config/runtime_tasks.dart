part of 'runtime_view.dart';

const _standardPorts = [
  'mixed-port',
  'port',
  'socks-port',
  'redir-port',
  'tproxy-port',
];

extension _RuntimeTasks on _RuntimeViewState {
  String? _priority() {
    if (stale || snapshot!.status == InspectionStatus.stale) {
      return t(
        '请重新读取。未保存的草稿仍在本页。',
        'Refresh to check the session. Drafts are kept here.',
      );
    }
    if (projection.previous) {
      return _hasLive
          ? t(
              '上一版仍在运行，当前预计值尚未核实。',
              'The previous version is running. Current expectations are unverified.',
            )
          : t('上次提交与本次预览不同。', 'Last submission differs from this preview.');
    }
    if (suspended.isNotEmpty) {
      return t(
        '其他订阅的草稿已暂存，切回后可继续编辑。',
        'Other drafts are kept until you leave.',
      );
    }
    if (draft.document.input.parts == null) {
      return t(
        '订阅源值不可用，未知字段未核实。',
        'Source unavailable. Unknown fields are unverified.',
      );
    }
    if (!_home) return null;
    for (final key in _standardPorts) {
      final reading = projection.field([key], readback);
      if (reading.evidence == RuntimeEvidence.live &&
          projection.saved[key] is int &&
          reading.value is int &&
          reading.value != projection.saved[key]) {
        final label = _label(key);
        return t(
          '$label预计 ${projection.saved[key]}，内核运行 ${reading.value}。请核对监听。',
          '$label expected ${projection.saved[key]}, live ${reading.value}. Check listeners.',
        );
      }
    }
    final mode = projection.proposed?['mode'];
    final rules = projection.proposed?['rules'];
    if (mode is String &&
        mode.toLowerCase() == 'rule' &&
        rules is List &&
        rules.isEmpty) {
      return t(
        '预计没有分流规则，普通未匹配请求将直连。',
        'No rules expected. Unmatched requests go direct.',
      );
    }
    if (projection.dns.constrained) {
      return t(
        '内核 IPv6 已设为关闭，DNS 的开启请求仍保留。',
        'Core IPv6 is configured off. The DNS request is retained.',
      );
    }
    if (draft.document.input.script) {
      return t('预览沿用上次脚本结果。', 'Preview uses the last script result.');
    }
    return null;
  }

  String _shortValue(List<String> p) {
    final reading = _reading(p);
    if (reading.value == null) return t('未设置', 'Unset');
    final prefix = switch (reading.evidence) {
      RuntimeEvidence.live =>
        projection.previous ? t('上一版运行', 'Previous') : t('运行', 'Live'),
      RuntimeEvidence.parsed =>
        projection.previous ? t('上一版解析', 'Previous parse') : t('解析', 'Parsed'),
      RuntimeEvidence.expected => t('预计', 'Expected'),
    };
    return '$prefix ${_readingText(p, reading)}';
  }

  Widget _tasks() {
    final count = draft.existing.length;
    final tasks = <Widget>[
      RuntimeOutboundRow(
        draft: draft,
        projection: projection,
        readback: projection.previous ? const {} : readback,
        selections:
            widget.preview == null &&
                ref.read(activeScopeProvider) == draft.document.input.scope
            ? ref.read(currentProfileProvider)?.selectedMap ?? const {}
            : const {},
        stale: stale || busy,
        update: _update,
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.dns,
        title: t('域名解析', 'DNS'),
        value: _shortValue(['dns', 'enable']),
        onTap: () => _open(['dns']),
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.network,
        title: t('内核 IPv6', 'Core IPv6'),
        value: _shortValue(['ipv6']),
        onTap: () => _edit(['ipv6']),
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.vpn,
        title: 'Android VPN',
        value: _vpnStatus,
        onTap: _vpn,
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.localNetwork,
        title: t('端口与监听', 'Ports & listeners'),
        value: _shortValue(['mixed-port']),
        onTap: _ports,
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.edit,
        title: t('我的修改', 'My edits'),
        value: t('已存 $count 项', '$count saved'),
        onTap: () => _showFields(RuntimeFilter.overrides),
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.timeline,
        title: t('运行差异', 'Differences'),
        value: '',
        onTap: () => _showFields(RuntimeFilter.differences),
      ),
      RuntimeTaskRow(
        icon: SurgeIcons.list,
        title: t('全部字段', 'All fields'),
        value: '',
        onTap: () => _showFields(RuntimeFilter.all),
      ),
    ];
    return SurgeListSurface(
      child: Column(
        children: [
          for (final (i, task) in tasks.indexed) ...[
            if (i != 0)
              Divider(
                height: 0,
                indent: 46,
                thickness: colors.spacing.hairline,
                color: colors.separator,
              ),
            task,
          ],
        ],
      ),
    );
  }

  void _showFields(RuntimeFilter next) {
    fieldsOpen = true;
    filter = next;
    _open([]);
  }

  String get _vpnStatus {
    final status = androidVpnSummary(
      readback['android'],
      zh: Localizations.localeOf(context).languageCode == 'zh',
    );
    if (projection.previous && readback['android'] != null) {
      return t('上一版 · $status', 'Previous · $status');
    }
    return status;
  }

  String? get _fakeIpStatus {
    if (draft.global ||
        draft.dirty ||
        projection.previous ||
        valueAt(readback['live'], ['dns', 'enable']) != true) {
      return null;
    }
    final pools = readback['fakeIpPools'];
    if (pools is! Map) return null;
    String? storage(dynamic state) => switch (state) {
      'memory' => t('内存', 'Memory'),
      'disk' => t('磁盘', 'Disk'),
      'absent' => t('未建池', 'No pool'),
      'inactive' => t('未启用', 'Inactive'),
      _ => null,
    };
    final v4 = storage(pools['ipv4']);
    final v6 = storage(pools['ipv6']);
    if (v4 == null || v6 == null) return null;
    return t(
      'Fake-IP · IPv4 $v4 · IPv6 $v6',
      'Fake-IP cache · IPv4 $v4 · IPv6 $v6',
    );
  }

  String get _dnsStatus {
    final core = _shortValue(['ipv6']);
    final request = _detailValue(dnsIpv6Path, projection.intent);
    final access = switch (androidVpnIpv6(readback['android'])) {
      true => t('已接管', 'Captured'),
      false => t('未接管', 'Not captured'),
      null => t('未核实', 'Unverified'),
    };
    final vpn = projection.previous ? t('上一版 VPN', 'Previous VPN') : 'VPN';
    final pool = _fakeIpStatus;
    return [
      t('内核 IPv6 · $core', 'Core IPv6 · $core'),
      t('DNS IPv6 · 请求$request', 'DNS IPv6 · Requested $request'),
      t('$vpn IPv6 · $access', '$vpn IPv6 · $access'),
      ?pool,
      t('解析配置不能证明某次查询结果。', 'Parsed settings do not verify individual queries.'),
    ].join('\n');
  }

  Future<void> _vpn() async {
    final origin = draft;
    final scope = origin.scope;
    final open = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (c) => ValueListenableBuilder<int>(
          valueListenable: _evidenceRevision,
          builder: (c, _, _) {
            if (!mounted || !identical(snapshot?.draft, origin)) {
              return CommonScaffold(
                title: 'Android VPN',
                body: Center(
                  child: Text(
                    settingsText(c, '订阅已切换，请重新打开。', 'Profile changed. Reopen.'),
                  ),
                ),
              );
            }
            return CommonScaffold(
              title: 'Android VPN',
              backgroundColor: colors.background,
              body: ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  32 + MediaQuery.paddingOf(c).bottom,
                ),
                children: [
                  if (stale) Text(t('快照已过期', 'Stale snapshot')),
                  if (projection.previous)
                    Text(
                      t(
                        '配置块为当前预计，手机回执来自上一版。',
                        'The current configuration is expected. The device receipt belongs to the previous version.',
                      ),
                    ),
                  AndroidVpnEvidenceView(
                    vpn: readback['android'],
                    configuredMtu: valueAt(projection.saved, ['tun', 'mtu']),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(t('查看 TUN 配置块', 'View TUN configuration')),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (open == true && _current(origin, scope)) _open(['tun']);
  }

  // Receipts are paired with the exact committed document and order.
  // Even an unchanged row in a different draft has no matching receipt.
  bool _pairedPort(String key) =>
      !draft.global &&
      !draft.dirty &&
      !projection.previous &&
      projection.submitted != null &&
      readback.isNotEmpty &&
      deepConfigEquals(projection.saved[key], projection.submitted![key]);

  List<bool> _startStates(String key, String receipt) {
    final items = projection.saved[key];
    final raw = readback[receipt];
    if (items is! List ||
        raw is! List ||
        raw.length != items.length ||
        raw.any((e) => e is! bool) ||
        !_pairedPort(key) ||
        valueAt(readback, ['parsedCounts', key]) != items.length) {
      return const [];
    }
    return raw.cast<bool>();
  }

  String _startStatus(Object? started) => switch (started) {
    true => t('内核已启动', 'Started by core'),
    false => t('内核未启动', 'Not started'),
    _ => t('启动未核实', 'Start unverified'),
  };

  Iterable<Widget> _extraPorts(BuildContext c) sync* {
    final saved = projection.saved;
    final tunnels = saved['tunnels'];
    final labels = {
      'dns': t('DNS 监听', 'DNS listener'),
      'external-controller': t('本地控制器', 'Local controller'),
      'ss-config': 'Shadowsocks',
      'vmess-config': 'VMess',
      'tuic-server': 'TUIC',
    };
    final enabled = labels.keys.where(
      (key) => switch (key) {
        'tuic-server' => valueAt(saved, [key, 'enable']) == true,
        'dns' =>
          valueAt(saved, [key, 'enable']) == true &&
              switch (valueAt(saved, [key, 'listen'])) {
                final String s =>
                  s.isNotEmpty && int.tryParse(s.split(':').last) != 0,
                _ => false,
              },
        _ => saved[key] is String && (saved[key] as String).isNotEmpty,
      },
    );
    if (enabled.isEmpty && (tunnels is! List || tunnels.isEmpty)) return;
    yield const Divider(height: 24);
    yield Text(
      t('其他服务与转发', 'Services & forwarding'),
      style: context.typography.controlLabel,
    );
    yield Text(
      t(
        '仅核对已配置的监听，不代表认证或转发成功。',
        'A bound socket does not confirm authentication or delivery.',
      ),
      style: context.typography.supporting,
    );
    Widget row(String key, String label, Object? started) => ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(label, style: context.typography.controlLabel),
          Text(
            _startStatus(started),
            style: context.typography.supporting.copyWith(
              color: Theme.of(c).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      onTap: () => Navigator.pop(c, [key]),
    );
    for (final key in enabled) {
      final state = switch (key) {
        'external-controller' => readback['controllerStarted'],
        'dns' => readback['dnsListenerStarted'],
        _ => valueAt(readback, ['legacyStarted', key]),
      };
      yield row(key, labels[key]!, _pairedPort(key) ? state : null);
    }
    if (tunnels is List && tunnels.isNotEmpty) {
      final states = _startStates('tunnels', 'tunnelStarted');
      var limit = 8;
      yield StatefulBuilder(
        builder: (context, more) => Column(
          children: [
            for (var i = 0; i < tunnels.length && i < limit; i++)
              row(
                'tunnels',
                t('转发 #${i + 1}', 'Forward #${i + 1}'),
                states.isEmpty ? null : states[i],
              ),
            if (limit < tunnels.length)
              TextButton(
                onPressed: () => more(() => limit += 8),
                child: Text(t('显示更多转发', 'More forwards')),
              ),
          ],
        ),
      );
    }
  }

  Widget _inboundRow(int index, Map item, List<bool> states) {
    final status = _startStatus(states.isEmpty ? null : states[index]);
    final protocol = switch (item['type']) {
      'socks' => 'SOCKS',
      'mixed' => t('混合', 'Mixed'),
      'http' => 'HTTP',
      _ => t('监听', 'Listener'),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '#${index + 1}  $protocol · $status',
            style: context.typography.controlLabel,
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 12,
            runSpacing: 2,
            children: [
              for (final part in listenerRiskParts(item, t))
                Text(
                  part,
                  style: context.typography.supporting.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _ports() async {
    final origin = draft;
    final scope = origin.scope;
    final items = projection.saved['listeners'];
    var limit = 8;
    final selection = await showDialog<List<String>>(
      context: context,
      builder: (c) => ValueListenableBuilder<int>(
        valueListenable: _evidenceRevision,
        builder: (c, _, _) {
          if (!mounted || !identical(snapshot?.draft, origin)) {
            return AlertDialog(
              content: Text(
                settingsText(c, '订阅已切换，请重新打开。', 'Profile changed. Reopen.'),
              ),
            );
          }
          final states = _startStates('listeners', 'inboundStarted');
          return AlertDialog(
            constraints: const BoxConstraints(maxWidth: 324),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 22, 20, 17),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            actionsPadding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            title: Text(
              t('端口与监听', 'Ports & listeners'),
              textAlign: TextAlign.center,
            ),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stale) Text(t('快照已过期', 'Stale snapshot')),
                Text(
                  t(
                    '运行端口和启动状态来自内核，外部可达性仍需验证。',
                    'Core readings show ports and startup status. External access is unverified.',
                  ),
                  style: context.typography.supporting,
                ),
                for (final key in _standardPorts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Text(_label(key)),
                        Text(
                          _shortValue([key]),
                          style: context.typography.supporting,
                        ),
                      ],
                    ),
                    onTap: () => Navigator.pop(c, [key]),
                  ),
                if (_reason(['mixed-port']) case final String reason)
                  Text(reason, style: context.typography.supporting),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('独立监听', 'Custom listeners')),
                  subtitle: Text(
                    t(
                      '地址与认证取自配置。关闭局域网访问也可能对外开放。',
                      'Address and authentication are configured values. LAN restrictions may not apply.',
                    ),
                  ),
                  onTap: () => Navigator.pop(c, ['listeners']),
                ),
                if (items is List)
                  StatefulBuilder(
                    builder: (context, showMore) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (index, item) in items.take(limit).indexed)
                          if (item is Map) _inboundRow(index, item, states),
                        if (items.length > limit)
                          TextButton(
                            onPressed: () => showMore(() => limit += 8),
                            child: Text(
                              t(
                                '显示更多监听（$limit/${items.length}）',
                                'More listeners ($limit/${items.length})',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ..._extraPorts(c),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(t('关闭', 'Close')),
              ),
            ],
          );
        },
      ),
    );
    if (selection == null || !_current(origin, scope)) return;
    final value = valueAt(draft.values, selection);
    if (value is List || value is Map) {
      _open(selection);
    } else {
      await _edit(selection);
    }
  }
}
