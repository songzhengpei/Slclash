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

  String get _dnsStatus {
    final core = _shortValue(['ipv6']);
    final request = _detailValue(dnsIpv6Path, projection.intent);
    final access = switch (androidVpnIpv6(readback['android'])) {
      true => t('已接管', 'Captured'),
      false => t('未接管', 'Not captured'),
      null => t('未核实', 'Unverified'),
    };
    final vpn = projection.previous ? t('上一版 VPN', 'Previous VPN') : 'VPN';
    return t(
      '内核 IPv6 · $core\nDNS IPv6 · 请求$request\n$vpn IPv6 · $access\n解析配置不能证明某次查询结果。',
      'Core IPv6 · $core\nDNS IPv6 · Requested $request\n$vpn IPv6 · $access\nParsed settings do not verify individual queries.',
    );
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

  Future<void> _ports() async {
    final origin = draft;
    final scope = origin.scope;
    final items = projection.saved['listeners'];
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
          return AlertDialog(
            title: Text(t('端口与监听', 'Ports & listeners')),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stale) Text(t('快照已过期', 'Stale snapshot')),
                Text(
                  t(
                    '运行端口来自内核回读。实际绑定、外部可达性和系统占用仍需单独核实。',
                    'Core port readings do not establish binding, availability or external reachability.',
                  ),
                  style: context.typography.supporting,
                ),
                for (final key in _standardPorts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_label(key)),
                    subtitle: Text(_shortValue([key])),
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
                  for (final (index, item) in items.take(8).indexed)
                    if (item is Map)
                      Text(
                        '#${index + 1}  ${listenerRisk(item, t)}',
                        style: context.typography.supporting,
                      ),
                if (items is List && items.length > 8)
                  Text(
                    t(
                      '仅列前 8 项，点按独立监听查看全部。',
                      'First eight shown. Tap Custom listeners for all.',
                    ),
                  ),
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
    if (valueAt(draft.values, selection) is List) {
      _open(selection);
    } else {
      await _edit(selection);
    }
  }
}
