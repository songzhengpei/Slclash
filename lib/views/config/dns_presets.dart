part of 'dns.dart';

class _DnsPresets extends StatelessWidget {
  const _DnsPresets({required this.editable});
  final bool editable;

  @override
  Widget build(BuildContext context) {
    String copy(String zh, String en) => settingsText(context, zh, en);
    final groups = _PresetStyle(
      editable: editable,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            _PresetGroup(
              title: copy('服务与协议', 'Service & protocols'),
              rows: const [
                StatusItem(),
                ListenItem(),
                IPv6Item(),
                RespectRulesItem(),
                PreferH3Item(),
                UseHostsItem(),
                UseSystemHostsItem(),
              ],
            ),
            _PresetGroup(
              title: copy('解析模式', 'Resolution mode'),
              rows: const [
                DnsModeItem(),
                FakeIpRangeItem(),
                FakeIpFilterItem(),
              ],
            ),
            _PresetGroup(
              title: copy('解析服务器', 'DNS servers'),
              rows: const [
                DefaultNameserverItem(),
                NameserverItem(),
                ProxyServerNameserverItem(),
                NameserverPolicyItem(),
                FallbackItem(),
              ],
            ),
            _PresetGroup(
              title: copy('使用备用服务器的条件', 'Fallback filters'),
              rows: const [
                GeoipItem(),
                GeoipCodeItem(),
                GeositeItem(),
                IpcidrItem(),
                DomainItem(),
              ],
            ),
          ],
        ),
      ),
    );
    if (editable) return groups;
    final theme = Theme.of(context);
    final surge = SurgeTheme.of(context);
    final muted = Color.lerp(surge.textSecondary, surge.background, .1)!;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      readOnly: true,
      label: copy('应用预设 · 仅查看', 'App presets, read only'),
      child: Theme(
        data: theme.copyWith(
          extensions: [
            ...theme.extensions.values.where(
              (extension) => extension is! SurgeTheme,
            ),
            surge.copyWith(
              textPrimary: surge.textSecondary,
              textSecondary: muted,
            ),
          ],
        ),
        child: groups,
      ),
    );
  }
}

class _PresetStyle extends InheritedWidget {
  const _PresetStyle({required this.editable, required super.child});
  final bool editable;
  static _PresetStyle? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PresetStyle>();
  @override
  bool updateShouldNotify(_PresetStyle oldWidget) =>
      oldWidget.editable != editable;
}

class _PresetGroup extends StatelessWidget {
  const _PresetGroup({required this.title, required this.rows});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 7),
          child: Text(
            title,
            style: context.typography.sectionTitle.copyWith(
              color: surge.textSecondary,
            ),
          ),
        ),
        SurgeListSurface(
          child: Column(
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 0,
                    indent: 48,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                row,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

enum _DnsField {
  status,
  listen,
  ipv6,
  respectRules,
  preferH3,
  useHosts,
  useSystemHosts,
  dnsMode,
  fakeIpRange,
  fakeIpFilter,
  defaultNameserver,
  nameserver,
  proxyServerNameserver,
  nameserverPolicy,
  fallback,
  geoip,
  geoipCode,
  geosite,
  ipcidr,
  domain,
}

// Never echo a resolver's credentials, path, query or Mihomo fragment.
// Keep CIDR notation and filter patterns separate from URL parsing.
String _dnsPreview(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '—';
  if (RegExp(r'^[0-9a-fA-F:.]+/\d{1,3}$').hasMatch(value) ||
      RegExp(r'^(?:(?:geosite|rule-set):)?[+*.\w-]+$').hasMatch(value) ||
      RegExp(r'^[a-fA-F0-9:]+:[a-fA-F0-9:]+$').hasMatch(value)) {
    return value;
  }
  final qualified = value.contains('://');
  final uri = Uri.tryParse(qualified ? value : '//$value');
  if (uri == null ||
      uri.host.isEmpty ||
      !RegExp(r'^[a-zA-Z0-9:._-]+$').hasMatch(uri.host)) {
    return '•••';
  }
  if (qualified &&
      !const {
        'http',
        'https',
        'tls',
        'udp',
        'tcp',
        'quic',
        'dhcp',
        'h3',
        'system',
        'rcode',
      }.contains(uri.scheme)) {
    return '•••';
  }
  final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
  return [
    if (qualified) '${uri.scheme}://',
    host,
    if (uri.hasPort) ':${uri.port}',
  ].join();
}

String _listPreview(OpenDelegate delegate, String empty) {
  final entries = switch (delegate.widget) {
    ListInputPage(:final items) => items.map(_dnsPreview),
    MapInputPage(:final map) => map.entries.map(
      (e) => '${_dnsPreview(e.key)} → ${_dnsPreview(e.value)}',
    ),
    _ => const <String>[],
  };
  if (entries.isEmpty) return empty;
  return entries.take(3).join(' · ') + (entries.length > 3 ? ' …' : '');
}

// Reuse the original delegates so editor validation and updates stay identical.
Widget _presetRow<T>(BuildContext context, _DnsField field, ListItem<T> item) {
  final style = _PresetStyle.of(context);
  if (style == null) return item;
  final editable = style.editable;
  final surge = SurgeTheme.of(context);
  String copy(String zh, String en) => settingsText(context, zh, en);
  final title = switch (field) {
    _DnsField.status => copy('启用 DNS', 'Enable DNS'),
    _DnsField.listen => copy('监听地址', 'Listen address'),
    _DnsField.ipv6 => copy('预设 IPv6', 'Preset IPv6'),
    _DnsField.respectRules => copy('按分流规则查询', 'Follow routing rules'),
    _DnsField.preferH3 => 'PreferH3',
    _DnsField.useHosts => copy('使用 Hosts', 'Use Hosts'),
    _DnsField.useSystemHosts => copy('使用系统 Hosts', 'Use system Hosts'),
    _DnsField.dnsMode => copy('DNS 模式', 'DNS mode'),
    _DnsField.fakeIpRange => copy('Fake-IP 范围', 'Fake-IP range'),
    _DnsField.fakeIpFilter => copy('Fake-IP 过滤', 'Fake-IP filter'),
    _DnsField.defaultNameserver => copy(
      '解析 DNS 服务器地址',
      'Resolve DNS server addresses',
    ),
    _DnsField.nameserver => copy('日常解析服务器', 'Primary servers'),
    _DnsField.proxyServerNameserver => copy(
      '解析节点地址',
      'Resolve proxy addresses',
    ),
    _DnsField.nameserverPolicy => copy('域名解析策略', 'Nameserver policy'),
    _DnsField.fallback => copy('备用服务器', 'Fallback servers'),
    _DnsField.geoip => 'GeoIP',
    _DnsField.geoipCode => copy('地区码', 'Region code'),
    _DnsField.geosite => 'Geosite',
    _DnsField.ipcidr => copy('IP 段', 'IP ranges'),
    _DnsField.domain => copy('域名', 'Domains'),
  };
  final delegate = item.delegate;
  final leading = CustomPaint(
    size: const Size.square(20),
    painter: _DnsPresetIcon(field, surge.textPrimary.withValues(alpha: .85)),
  );
  const padding = EdgeInsets.only(left: 16, right: 12);
  final hint = switch (field) {
    _DnsField.status => copy('关闭后使用系统 DNS', 'Use system DNS when off'),
    _DnsField.ipv6 => copy('允许返回 IPv6 地址（AAAA）', 'Allow IPv6 answers (AAAA)'),
    _DnsField.respectRules => copy(
      '请先设置解析节点地址的 DNS 服务器',
      'Requires proxy node resolvers',
    ),
    _DnsField.preferH3 => copy('DoH 优先使用 HTTP/3', 'Prefer HTTP/3 for DoH'),
    _ => null,
  };
  if (delegate is SwitchDelegate) {
    final on = delegate.value;
    final tile = ListItem(
      leading: leading,
      title: Text(title),
      subtitle: hint == null ? null : Text(hint),
      minTileHeight: hint == null ? 51 : 60,
      minVerticalPadding: 9,
      padding: padding,
      onTap: editable ? () => delegate.onChanged?.call(!on) : null,
      trailing: editable
          ? ExcludeSemantics(
              child: IgnorePointer(
                child: SurgeSwitch(
                  glass: true,
                  value: on,
                  onChanged: delegate.onChanged,
                ),
              ),
            )
          : Text(
              on ? copy('开', 'On') : copy('关', 'Off'),
              style: context.typography.itemLabel.copyWith(
                color: on ? surge.textPrimary : surge.textSecondary,
              ),
            ),
    );
    return editable
        ? MergeSemantics(
            child: Semantics(toggled: on, child: tile),
          )
        : tile;
  }

  final detailStyle = context.typography.supporting.copyWith(
    color: surge.textSecondary,
  );
  final preview = switch (delegate) {
    OpenDelegate() => _listPreview(delegate, copy('未设置', 'Not set')),
    InputDelegate() => _dnsPreview(delegate.value),
    OptionsDelegate<T>() => delegate.textBuilder(delegate.value),
    _ => '',
  };
  final below = delegate is OpenDelegate || preview.length > 19;
  final label = below
      ? Text(title)
      : LayoutBuilder(
          builder: (context, constraints) {
            final value = Text(preview, style: detailStyle);
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(15) * 16) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(title), const SizedBox(height: 3), value],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(title)),
                const SizedBox(width: 8),
                Flexible(child: value),
              ],
            );
          },
        );
  final detail = below
      ? Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis)
      : null;
  final height = below ? 60.0 : 51.0;
  if (!editable) {
    return ListItem(
      leading: leading,
      title: label,
      subtitle: detail,
      minTileHeight: height,
      minVerticalPadding: 9,
      padding: padding,
    );
  }
  const next = SlIcon(SurgeIcons.chevronRight, size: 18);
  if (delegate is OpenDelegate) {
    return ListItem<T>.open(
      leading: leading,
      title: label,
      subtitle: detail,
      trailing: next,
      minTileHeight: height,
      minVerticalPadding: 9,
      padding: padding,
      delegate: delegate,
    );
  }
  if (delegate is InputDelegate) {
    return ListItem<T>.input(
      leading: leading,
      title: label,
      subtitle: detail,
      trailing: next,
      minTileHeight: height,
      minVerticalPadding: 9,
      padding: padding,
      delegate: delegate,
    );
  }
  return ListItem<T>.options(
    leading: leading,
    title: label,
    subtitle: detail,
    trailing: const SlIcon(SurgeIcons.expand, size: 18),
    minTileHeight: height,
    minVerticalPadding: 9,
    padding: padding,
    delegate: delegate as OptionsDelegate<T>,
  );
}
