part of 'tools.dart';

List<Widget> _settings(
  WidgetRef ref,
  bool developer,
  String query, {
  bool showShortcuts = true,
}) {
  final context = ref.context;
  final state = ref.watch(moreToolsSelectorStateProvider);
  final mode = ref.watch(
    themeSettingProvider.select((value) => value.themeMode),
  );
  final labels = context.appLocalizations;
  String copy(String zh, String en) => settingsText(context, zh, en);
  final surge = SurgeTheme.of(context);
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  final searching = query.isNotEmpty;
  final terms = query.split(RegExp(r'\s+'));
  bool matches(String text) {
    if (!searching) return true;
    final lower = text.toLowerCase();
    return terms.every(lower.contains);
  }

  final updateAliases = searching && request.updates.enabled
      ? '检查更新 检查更新版本 关于与更新 check for updates check update'
      : '';
  final items = <Widget>[];
  void heading(String title) {
    items.add(
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 7),
        child: Text(
          title,
          style: context.typography.sectionTitle.copyWith(
            color: surge.textSecondary,
          ),
        ),
      ),
    );
  }

  String shortcutAliases(PageLabel page) => switch (page) {
    PageLabel.requests => '请求记录 访问记录 请求历史 request history access history',
    PageLabel.connections => '连接详情 活动连接 断开连接 connection details disconnect',
    PageLabel.resources => '地区数据 地理数据 资源文件 GeoIP GeoSite MMDB ASN region data',
    PageLabel.logs =>
      '运行日志 导出日志 日志级别 runtime logs export logs'
          '${BetaDiagnostics.available ? ' 运行体检 beta diagnostics' : ''}',
    _ => '',
  };
  final shortcuts = state.navigationItems
      .where(
        (item) =>
            !searching ||
            matches(
              '${item.label.name} ${Intl.message(item.label.name)} ${shortcutAliases(item.label)}',
            ),
      )
      .toList();
  if (showShortcuts && shortcuts.isNotEmpty) {
    heading(copy('运行工具', 'Runtime tools'));
    items.add(ToolsShortcuts(items: shortcuts));
  }

  void group(String title, List<Widget> entries) {
    if (entries.isEmpty) return;
    items.add(
      _SettingsGroup(
        title: title,
        top: items.isEmpty ? 0 : 8,
        entries: entries,
      ),
    );
  }

  _ToolsEntry link(_Glyph glyph, String title, String? note, Widget page) =>
      _ToolsEntry(
        glyph,
        note,
        _SurgeOpenTile(
          leading: const SlIcon(SurgeIcons.settings),
          title: title,
          child: page,
        ),
      );

  // Never materialize a subscription, start the core or sample a listener
  // from the tools index. Only summarize an acknowledged, matching session.
  final profile = ref.watch(
    currentProfileProvider.select(
      (v) => v == null ? null : (id: v.id, overwriteType: v.overwriteType),
    ),
  );
  final scope = profile == null ? null : ref.watch(activeScopeProvider);
  final record = scope == null ? null : ref.watch(runtimeRecordProvider);
  final submitted =
      record != null &&
          record.config.currentProfileId == profile?.id &&
          record.document?.input.scope == scope &&
          ref.watch(isStartProvider) &&
          !ref.watch(suspendProvider) &&
          !ref.watch(isSmartStoppedProvider)
      ? record.document?.submitted
      : null;
  String? count(String key, String unit) {
    final rows = submitted?[key];
    if (rows is! List || rows.isEmpty) return null;
    return copy('${rows.length} $unit', '${rows.length}');
  }

  final dns = submitted?['dns'];
  final dnsMode = dns is Map && dns['enable'] == true
      ? switch (dns['enhanced-mode']) {
          'fake-ip' => 'Fake-IP',
          'redir-host' => 'Redir-Host',
          _ => null,
        }
      : null;
  final vpn = system.isAndroid ? ref.watch(vpnSettingProvider) : null;
  final access = vpn?.accessControlProps;
  final log = submitted?['log-level'];
  String? editSummary() {
    if (scope == null) return null;
    final store = ref.watch(runtimeOverridesProvider);
    // My changes opens the local subscription scope, not the global tab.
    final keys = editsIn(store, scope);
    return keys.isEmpty ? null : copy('${keys.length} 项', '${keys.length}');
  }

  group(copy('网络连接', 'Network'), [
    if (matches(
      '${labels.network} 网络连接 网络与解析 网络与 VPN Android VPN 仅代理模式 接管状态 建立回执 手机限制 绑定失败 系统代理状态 接口 智能暂停 可信网络 触发应用 暂停应用 绕过 排除域名 系统代理 协议栈 IPv6 TUN MTU smart pause network receipt interface proxy only route bypass system proxy stack',
    ))
      link(
        _Glyph.network,
        copy('网络与 VPN', 'Network & VPN'),
        vpn == null
            ? null
            : vpn.enable
            ? copy('VPN 模式', 'VPN')
            : copy('仅代理', 'Proxy only'),
        const RuntimeView(section: RuntimeSection.network),
      ),
    if (matches(
      'DNS 网络连接 网络与解析 域名解析 来源 预设 模板 覆写 自动补全 系统解析 解析限制 IPv6 AAAA 主机映射 hosts fake-ip nameserver preset resolver override fallback',
    ))
      link(
        _Glyph.dns,
        'DNS',
        dnsMode,
        const RuntimeView(section: RuntimeSection.dns),
      ),
    if (matches(
      '${labels.basicConfig} 基本配置 网络连接 混合端口 自动端口 固定端口 端口占用 局域网 端口与局域网 端口与监听 监听器 监听地址 入站 认证风险 实际端口 实际监听 通配地址 ports listeners inbound LAN basic config',
    ))
      link(
        _Glyph.ports,
        copy('端口与局域网', 'Ports & LAN'),
        switch (submitted?['allow-lan']) {
          true => copy('局域网已开启', 'LAN enabled'),
          false => copy('局域网已关闭', 'LAN disabled'),
          _ => null,
        },
        const RuntimeView(section: RuntimeSection.ports),
      ),
    if (access != null &&
        matches(
          '${labels.accessControl} 网络连接 应用范围 访问控制 分应用代理 VPN 白名单 黑名单 绕过应用 排除应用 哪些应用使用 VPN access control apps app scope per-app proxy bypass apps whitelist',
        ))
      link(
        _Glyph.access,
        copy('应用范围', 'App scope'),
        !access.enable
            ? copy('未启用', 'Off')
            : access.mode == AccessControlMode.acceptSelected
            ? copy('仅选中应用', 'Selected only')
            : copy('排除所选', 'Exclude selected'),
        const AccessView(),
      ),
  ]);
  group(copy('代理与分流', 'Proxies & routing'), [
    if (matches('代理与分流 节点 服务器 代理集 代理提供商 测速 proxies nodes providers test url'))
      link(
        _Glyph.nodes,
        copy('节点', 'Nodes'),
        submitted?['proxy-providers'] is Map &&
                (submitted!['proxy-providers'] as Map).isNotEmpty
            ? null
            : count('proxies', '个'),
        const RuntimeView(section: RuntimeSection.nodes),
      ),
    if (matches(
      '代理与分流 策略组 代理组 自动选择 负载均衡 proxy-groups groups url-test load-balance',
    ))
      link(
        _Glyph.groups,
        copy('策略组', 'Proxy groups'),
        count('proxy-groups', '组'),
        const RuntimeView(section: RuntimeSection.groups),
      ),
    if (matches(
      '代理与分流 代理与规则 出站与规则 流量去向 进程 当前出站 默认出站 指定出口 分流规则 兜底规则 空规则 只有节点 直连 规则链 规则集 匹配 无规则 MATCH DIRECT rules routing default route fallback',
    ))
      link(
        _Glyph.rules,
        copy('规则', 'Rules'),
        count('rules', '条'),
        const RuntimeView(section: RuntimeSection.rules),
      ),
    if (matches(
      '代理与分流 订阅覆写与脚本 进阶配置 规则与脚本 模板 脚本 覆写 subscription overrides scripts',
    ))
      link(
        _Glyph.subscription,
        copy('订阅覆写与脚本', 'Profiles & scripts'),
        switch (profile?.overwriteType) {
          OverwriteType.standard => copy('标准', 'Standard'),
          OverwriteType.custom => copy('自定义', 'Custom'),
          OverwriteType.script => copy('脚本', 'Script'),
          null => null,
        },
        const SubscriptionActionsView(),
      ),
    if (searching &&
        matches(
          '${labels.addedRules} 附加规则 全局附加规则 全局规则 added rules additional rules',
        ))
      link(_Glyph.rules, labels.addedRules, null, const AddedRulesView()),
    if (searching && matches('${labels.script} 配置脚本 覆写 模板 script override'))
      link(_Glyph.script, labels.script, null, const ScriptsView()),
    if (searching)
      for (final (title, path) in _protocolMatches(query, zh))
        link(_Glyph.runtime, title, null, RuntimeView(initialQuery: path)),
  ]);
  group(copy('更多设置', 'More settings'), [
    if (matches(
      '${labels.basicConfig} ${labels.advancedConfig} 高级设置 基本配置 进阶配置 内核与覆写 运行配置 当前运行 来源 回读 内核 会话 状态 日志 控制器 TCP UA basic advanced config settings runtime config sources readback session status log level',
    ))
      link(
        _Glyph.config,
        copy('高级设置', 'Advanced'),
        switch (log) {
          'debug' => copy('日志 · 调试', 'Log · Debug'),
          'info' => copy('日志 · 常规', 'Log · Info'),
          'warning' => copy('日志 · 警告', 'Log · Warning'),
          'error' => copy('日志 · 错误', 'Log · Error'),
          'silent' => copy('静默日志', 'Log · Silent'),
          _ => null,
        },
        const RuntimeView(section: RuntimeSection.advanced),
      ),
    if (matches(
      '我的修改 覆写与修改 全局 局部 恢复跟随 取消覆写 冲突 待处理 my edits changes global local conflicts inherit reset',
    ))
      link(
        _Glyph.edits,
        copy('我的修改', 'My changes'),
        editSummary(),
        const RuntimeView(section: RuntimeSection.edits),
      ),
    if (searching &&
        matches('运行差异 上一版 偏差 未核实 runtime differences previous unverified'))
      link(
        _Glyph.differences,
        copy('运行差异', 'Differences'),
        null,
        const RuntimeView(initialFilter: RuntimeFilter.differences),
      ),
    if (searching &&
        matches('全部字段 YAML 草稿 源文件 原文 规范化 all fields draft source file'))
      link(
        _Glyph.runtime,
        copy('全部字段', 'All fields'),
        'YAML',
        const RuntimeView(initialFields: true),
      ),
    if (searching)
      for (final (filter, cn, en, keywords) in [
        (RuntimeFilter.supplied, '订阅已提供', 'Supplied', '订阅提供 profile values'),
        (
          RuntimeFilter.additions,
          '默认与补全',
          'Defaults & additions',
          '应用补全 app additions',
        ),
        (RuntimeFilter.overrides, '已存覆写', 'Overrides', '已覆写 overrides'),
      ])
        if (matches('$cn $en $keywords'))
          link(
            _Glyph.runtime,
            copy(cn, en),
            null,
            RuntimeView(initialFilter: filter),
          ),
  ]);
  group(copy('应用与维护', 'App & maintenance'), [
    if (matches(
      '${labels.application} 应用程序 启动 统计 自动更新 application startup usage statistics',
    ))
      const _ToolsEntry(_Glyph.app, null, _SettingItem()),
    if (matches(
      '${labels.theme} 主题 动态色 深色 浅色 字号 字体 应用图标 theme color dark light text size font icon',
    ))
      _ToolsEntry(_Glyph.theme, switch (mode) {
        ThemeMode.system => labels.auto,
        ThemeMode.light => labels.light,
        ThemeMode.dark => labels.dark,
      }, const _ThemeItem()),
    if (matches('${labels.language} 语言 中文 英语 language English Chinese'))
      const _ToolsEntry(_Glyph.language, null, _LocaleItem()),
    if (matches(
      '${labels.backupAndRestore} 备份 恢复 重置 出厂 文件 WebDAV backup restore reset file',
    ))
      const _ToolsEntry(_Glyph.backup, null, _BackupItem()),
    if (system.isDesktop && matches(labels.hotkeyManagement))
      const _ToolsEntry(_Glyph.keyboard, null, _HotkeyItem()),
    if (developer && matches(labels.developerMode))
      const _ToolsEntry(_Glyph.developer, null, _DeveloperItem()),
    if (matches(
      '${labels.about} 关于 版本 项目 about version $updateAliases',
    ))
      const _ToolsEntry(_Glyph.about, null, _InfoItem()),
  ]);
  if (!searching) return items;

  // Match the public schema only. Values, dynamic keys and source attribution
  // belong to RuntimeView and are resolved only when the user opens it.
  final fields = <(String, String)>[];
  final dottedQuery = terms.join('.').replaceAll('/', '.');
  for (final MapEntry(key: parent, value: keys) in runtimeSchema.entries) {
    if (parent.contains('*')) continue;
    for (final key in keys.keys) {
      final path = parent.isEmpty ? key : '${parent.replaceAll('/', '.')}.$key';
      // The DNS category already matches both DNS and its Chinese alias.
      if (path == 'dns') continue;
      final cn = runtimeFieldNames[key];
      final en =
          runtimeFieldEnglishNames[key] ??
          '${key[0].toUpperCase()}${key.substring(1).replaceAll('-', ' ')}';
      final label = zh && cn != null ? cn : en;
      final name = switch (path) {
        'ipv6' => copy('代理 IPv6', 'Proxy IPv6'),
        'dns.ipv6' => 'DNS IPv6',
        'dns.enable' => copy('启用 DNS', 'Enable DNS'),
        'dns.listen' => copy('DNS 监听地址', 'DNS listen address'),
        'dns.fallback-filter.geoip' || 'dns.fallback-filter.geosite' => copy(
          'DNS 备用解析 · $label',
          'DNS fallback · $label',
        ),
        'geox-url.geoip' ||
        'geox-url.geosite' => copy('地理数据源 · $label', 'Geodata · $label'),
        'proxies' => copy('节点列表', 'Proxy list'),
        'proxy-groups' => copy('策略组列表', 'Group list'),
        'iptables.enable' => copy('启用防火墙规则', 'Enable firewall rules'),
        'ntp.enable' => copy('自动校时', 'Automatic time sync'),
        'ntp.port' => copy('校时端口', 'Time server port'),
        'sniffer.enable' => copy('启用流量嗅探', 'Inspect traffic'),
        'sniffer.sniffing' => copy('嗅探协议（旧版）', 'Legacy sniffing protocols'),
        'tun.enable' => copy('启用虚拟网卡', 'Enable virtual network adapter'),
        'tun.congestion-controller' => 'TUN · $label',
        'tuic-server.enable' => copy('启用 TUIC 服务', 'Enable TUIC server'),
        'tuic-server.listen' ||
        'tuic-server.congestion-controller' ||
        'tuic-server.private-key' ||
        'tuic-server.certificate' => 'TUIC · $label',
        'tls.certificate' || 'tls.private-key' => 'TLS · $label',
        _ => label,
      };
      if (path.toLowerCase() == dottedQuery || name.toLowerCase() == query) {
        fields.insert(0, (path, name));
      } else if (matches(
        "$path $name ${cn ?? ''} $en ${path == 'ipv6' ? '内核 IPv6' : ''}",
      )) {
        fields.add((path, name));
      }
    }
  }
  if (fields.isNotEmpty) {
    if (items.isNotEmpty) items.add(const SizedBox(height: 8));
    heading(copy('相关设置', 'Related settings'));
    for (final (index, (path, name)) in fields.indexed) {
      items.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AdvancedListRow(
            index: index,
            count: fields.length,
            indent: 48,
            child: Material(
              type: MaterialType.transparency,
              child: link(
                _Glyph.runtime,
                name,
                query.replaceAll('/', '.') == path.toLowerCase() &&
                        (path.contains('.') || path.contains('-'))
                    ? path
                    : null,
                RuntimeView(initialQuery: path),
              ),
            ),
          ),
        ),
      );
    }
  }
  if (items.isEmpty) {
    heading(copy('没有匹配的工具或字段', 'No matching tools or fields'));
  }
  return items;
}

// A protocol belongs to a collection, not to a particular named object.
// Search only public templates. RuntimeView handles the selected subscription
// after navigation, including the empty and unavailable cases.
Iterable<(String, String)> _protocolMatches(String query, bool zh) sync* {
  final words = query.split(RegExp(r'[./\s]+'));
  if (words.length == 1 && const {'dns', 'direct', 'reject'}.contains(query)) {
    return;
  }
  for (final (path, cn, en) in [
    ('proxies', '节点', 'Proxy'),
    ('listeners', '监听器', 'Listener'),
    ('proxy-groups', '代理组', 'Group'),
  ]) {
    final pattern = '$path/*';
    if (words.length == 3 &&
        words.first == path &&
        words[1] == '*' &&
        runtimeSchema[pattern]?.containsKey(words.last) == true) {
      yield (words.join('.'), path);
      continue;
    }
    for (final MapEntry(key: type, value: fields)
        in runtimeProtocolFields[pattern]!.entries) {
      final aliases = <String>{
        type,
        if (type == 'ss') 'shadowsocks',
        if (type == 'shadowsocks') 'ss',
        if (type == 'hysteria2') 'hy2',
        if (type == 'wireguard') 'wg',
      };
      if (!words.any(aliases.contains)) continue;
      final terms = {
        ...aliases,
        path,
        cn,
        en.toLowerCase(),
        '协议',
        '模板',
        'protocol',
        'template',
        '*',
        ...fields.keys,
      };
      if (words.every(terms.contains)) {
        yield ('${type.toUpperCase()} · ${zh ? cn : en}', path);
      }
    }
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({
    required this.title,
    required this.entries,
    required this.top,
  });
  final String title;
  final List<Widget> entries;
  final double top;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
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
                for (final (index, entry) in entries.indexed) ...[
                  if (index != 0)
                    Divider(
                      height: 0,
                      thickness: surge.spacing.hairline,
                      indent: 48,
                      color: surge.separator,
                    ),
                  entry,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Keep each destination's existing open action, dialog and reset guards.
class _ToolsEntry extends InheritedWidget {
  const _ToolsEntry(this.glyph, this.hint, Widget child) : super(child: child);
  final _Glyph glyph;
  final String? hint;

  static _ToolsEntry? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ToolsEntry>();

  @override
  bool updateShouldNotify(_ToolsEntry oldWidget) =>
      glyph != oldWidget.glyph || hint != oldWidget.hint;
}

class _ToolsRow extends StatelessWidget {
  const _ToolsRow({
    required this.entry,
    required this.title,
    required this.onTap,
    this.localeLabel,
  });
  final _ToolsEntry entry;
  final String title;
  final String? localeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final hint = localeLabel ?? entry.hint;
    final label = Text(
      title,
      style: context.typography.rowTitle.copyWith(color: surge.textPrimary),
    );
    final detail = hint == null
        ? null
        : Text(
            hint,
            style: context.typography.supporting.copyWith(
              color: surge.textSecondary,
            ),
          );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
          child: Row(
            children: [
              CustomPaint(
                size: const Size.square(20),
                painter: _ToolIconPainter(
                  entry.glyph,
                  surge.textPrimary.withValues(alpha: .85),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: detail == null
                    ? label
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth <
                              MediaQuery.textScalerOf(context).scale(15) * 16) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                label,
                                const SizedBox(height: 3),
                                detail,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: label),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: constraints.maxWidth / 2,
                                ),
                                child: detail,
                              ),
                            ],
                          );
                        },
                      ),
              ),
              const SizedBox(width: 5),
              SlIcon(
                localeLabel == null
                    ? SurgeIcons.chevronRight
                    : SurgeIcons.expand,
                size: 18,
                color: surge.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Glyph {
  runtime,
  differences,
  network,
  dns,
  config,
  groups,
  ports,
  access,
  nodes,
  rules,
  subscription,
  script,
  edits,
  app,
  theme,
  language,
  backup,
  keyboard,
  developer,
  about,
}

class _ToolIconPainter extends CustomPainter {
  const _ToolIconPainter(this.glyph, this.color);
  final _Glyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    void line(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void circle(double x, double y, double r) =>
        canvas.drawCircle(Offset(x, y), r, pen);
    void box(double x, double y, double w, double h, double r) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          pen,
        );
    switch (glyph) {
      case _Glyph.differences:
        line(2, 6, 17, 6);
        line(13, 2, 17, 6);
        line(2, 14, 17, 14);
        line(2, 14, 6, 18);
      case _Glyph.runtime:
        for (final y in [3.0, 13.0]) {
          box(2, y, 16, 5, 2);
          line(5, y + 2.5, 7, y + 2.5);
        }
        line(10, 8, 10, 13);
      case _Glyph.network:
        circle(10, 10, 8);
        canvas.drawOval(const Rect.fromLTWH(6.4, 2, 7.2, 16), pen);
        line(2, 10, 18, 10);
      case _Glyph.dns:
        for (final y in [2.5, 11.5]) {
          box(2, y, 16, 6, 2);
          line(5.3, y + 3, 6.1, y + 3);
          line(12, y + 3, 14.7, y + 3);
        }
      case _Glyph.config:
        for (final (x, y) in [(7.0, 4.0), (13.0, 10.0), (8.0, 16.0)]) {
          line(2, y, x - 2, y);
          circle(x, y, 2);
          line(x + 2, y, 18, y);
        }
      case _Glyph.ports:
        box(2, 3, 16, 14, 3);
        line(6, 7, 14, 7);
        for (final x in [6.0, 10.0, 14.0]) {
          line(x, 12, x, 14);
        }
      case _Glyph.access:
        box(3, 2, 14, 16, 3);
        line(8, 5, 12, 5);
        line(7, 11, 9, 13);
        line(9, 13, 13, 9);
      case _Glyph.nodes:
        circle(5, 6, 3);
        circle(15, 5, 2.5);
        circle(12, 15, 3);
        line(8, 6, 12, 5);
        line(7, 8, 10, 12.5);
        line(14, 7.5, 13, 12);
      case _Glyph.rules:
        for (final y in [4.0, 10.0, 16.0]) {
          line(2.5, y, 4, y);
          line(8, y, 17, y);
        }
      case _Glyph.subscription:
        box(3, 2, 14, 16, 2.5);
        line(7, 6, 13, 6);
        line(7, 10, 13, 10);
        line(7, 14, 10, 14);
      case _Glyph.script:
        line(6, 5, 2, 10);
        line(2, 10, 6, 15);
        line(14, 5, 18, 10);
        line(18, 10, 14, 15);
        line(12, 3, 8, 17);
      case _Glyph.edits:
        canvas.drawPath(
          Path()
            ..moveTo(3, 13)
            ..lineTo(13.5, 2.5)
            ..lineTo(17.5, 6.5)
            ..lineTo(7, 17)
            ..lineTo(2, 18)
            ..close(),
          pen,
        );
        line(11, 5, 15, 9);
        line(12, 17.5, 18, 17.5);
      case _Glyph.groups:
        box(2, 2, 6, 6, 1.5);
        box(12, 12, 6, 6, 1.5);
        canvas.drawPath(
          Path()
            ..moveTo(8, 5)
            ..lineTo(15, 5)
            ..lineTo(15, 12),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(5, 8)
            ..lineTo(5, 15)
            ..lineTo(12, 15),
          pen,
        );
      case _Glyph.app:
        for (final x in [2.5, 11.5]) {
          for (final y in [2.5, 11.5]) {
            box(x, y, 6, 6, 1.5);
          }
        }
      case _Glyph.theme:
        circle(10, 10, 8);
        canvas.drawArc(
          const Rect.fromLTWH(4.5, 4.5, 11, 11),
          -1.5708,
          3.1416,
          true,
          Paint()..color = color,
        );
      case _Glyph.language:
        line(2, 5, 12, 5);
        line(7, 2, 7, 5);
        canvas.drawPath(
          Path()
            ..moveTo(10, 5)
            ..quadraticBezierTo(9, 11, 2, 15)
            ..moveTo(4, 8)
            ..quadraticBezierTo(6, 12, 9, 13),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(9.5, 18)
            ..lineTo(14, 7)
            ..lineTo(18.5, 18),
          pen,
        );
        line(11, 15, 17, 15);
      case _Glyph.backup:
        canvas.drawPath(
          Path()
            ..moveTo(6, 14)
            ..cubicTo(0, 14, 0, 6.5, 5, 6.5)
            ..cubicTo(7, 0.5, 15, 2, 15.4, 7)
            ..cubicTo(20, 8, 19, 14, 14, 14),
          pen,
        );
        line(10, 18, 10, 9);
        canvas.drawPath(
          Path()
            ..moveTo(7, 12)
            ..lineTo(10, 9)
            ..lineTo(13, 12),
          pen,
        );
      case _Glyph.keyboard:
        box(1, 4, 18, 12, 2);
        for (final x in [5.0, 10.0, 15.0]) {
          line(x - 0.5, 8, x + 0.5, 8);
        }
        line(6, 12, 14, 12);
      case _Glyph.developer:
        canvas.drawPath(
          Path()
            ..moveTo(6, 6)
            ..lineTo(2, 10)
            ..lineTo(6, 14)
            ..moveTo(14, 6)
            ..lineTo(18, 10)
            ..lineTo(14, 14),
          pen,
        );
        line(12, 3, 8, 17);
      case _Glyph.about:
        circle(10, 10, 8);
        line(10, 6, 10, 6.4);
        line(10, 9.5, 10, 14);
    }
  }

  @override
  bool shouldRepaint(_ToolIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
