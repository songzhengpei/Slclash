part of 'tools.dart';

List<Widget> _settings(WidgetRef ref, bool developer, String query) {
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

  final shortcuts = state.navigationItems
      .where(
        (item) =>
            matches('${item.label.name} ${Intl.message(item.label.name)}'),
      )
      .toList();
  if (shortcuts.isNotEmpty) {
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

  final runtime = _ToolsEntry(
    _Glyph.runtime,
    searching ? copy('查看来源', 'Sources') : null,
    const _RuntimeItem(),
  );
  final differences = link(
    _Glyph.differences,
    copy('运行差异', 'Differences'),
    null,
    const RuntimeView(initialFilter: RuntimeFilter.differences),
  );
  final current = <Widget>[
    if (!searching)
      LayoutBuilder(
        builder: (context, constraints) {
          final textWidth =
              MediaQuery.textScalerOf(context).scale(15) * (zh ? 4 : 8);
          // Each half also needs its icon, chevron and row insets.
          if (constraints.maxWidth < (84 + textWidth) * 2) {
            return Column(
              children: [
                runtime,
                Divider(
                  height: 0,
                  indent: 48,
                  thickness: surge.spacing.hairline,
                  color: surge.separator,
                ),
                differences,
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: runtime),
                VerticalDivider(
                  width: 0,
                  indent: 12,
                  endIndent: 12,
                  color: surge.separator,
                ),
                Expanded(child: differences),
              ],
            ),
          );
        },
      )
    else ...[
      if (matches(
        '运行配置 当前运行 来源 回读 内核 会话 状态 当前订阅 runtime config sources core readback session status',
      ))
        runtime,
      if (matches('运行差异 上一版 偏差 未核实 runtime differences previous unverified'))
        differences,
    ],
    if (searching &&
        matches(
          'Android VPN 接管状态 建立回执 仅代理模式 手机限制 绑定失败 系统代理状态 interface MTU tun.mtu receipt proxy only',
        ))
      link(
        _Glyph.network,
        copy('接管状态', 'VPN status'),
        copy('运行配置', 'Runtime config'),
        const RuntimeView(),
      ),
  ];
  final edits = <Widget>[
    if (searching &&
        matches('覆写与修改 全部字段 YAML 草稿 源文件 原文 规范化 all fields draft source file'))
      link(
        _Glyph.runtime,
        copy('全部字段', 'All fields'),
        'YAML',
        const RuntimeView(initialFields: true),
      ),
    if (searching)
      for (final (filter, zh, en, keywords) in [
        (RuntimeFilter.supplied, '订阅已提供', 'Supplied', '订阅提供 profile values'),
        (
          RuntimeFilter.additions,
          '默认与补全',
          'Defaults & additions',
          '应用补全 app additions',
        ),
        (
          RuntimeFilter.overrides,
          '已存覆写',
          'Overrides',
          '覆写与修改 我的修改 已覆写 全局 局部 恢复跟随 取消覆写 冲突 待处理 global local edits conflicts inherit reset',
        ),
      ])
        if (matches('运行配置 runtime config $zh $en $keywords'))
          link(
            _Glyph.runtime,
            copy(zh, en),
            copy('运行配置', 'Runtime config'),
            RuntimeView(initialFilter: filter),
          ),
  ];
  final basic = <Widget>[
    if (matches(
      '${labels.basicConfig} 基本配置 网络与解析 内核 混合端口 自动端口 固定端口 端口占用 日志 局域网 测速 主机映射 控制器 进程 IPv6 TCP UA port basic config test URL LAN log level',
    ))
      _ToolsEntry(
        _Glyph.config,
        copy('端口与日志', 'Ports & logs'),
        const _ConfigItem(),
      ),
    if (matches(
      'DNS 网络与解析 域名解析 来源 预设 模板 覆写 自动补全 系统解析 解析限制 IPv6 AAAA fake-ip nameserver preset resolver override fallback',
    ))
      _ToolsEntry(
        _Glyph.dns,
        copy('来源与预设', 'Source & presets'),
        const _DnsItem(),
      ),
  ];
  final advanced = <Widget>[
    if (matches(
      '${labels.advancedConfig} 进阶配置 规则 脚本 模板 advanced config rules scripts',
    ))
      _ToolsEntry(
        _Glyph.advanced,
        copy('规则与脚本', 'Rules & scripts'),
        const _AdvancedConfigItem(),
      ),
    if (searching && matches('${labels.addedRules} 附加规则 全局规则 added rules'))
      link(
        _Glyph.advanced,
        labels.addedRules,
        labels.advancedConfig,
        const AddedRulesView(),
      ),
    if (searching && matches('${labels.script} 脚本 覆写 模板 script override'))
      link(
        _Glyph.advanced,
        labels.script,
        labels.advancedConfig,
        const ScriptsView(),
      ),
  ];
  final network = <Widget>[
    if (matches(
      '${labels.network} 网络与解析 Android VPN 仅代理模式 接管 IPv6 智能暂停 可信网络 触发应用 路由 局域网 绕过 排除域名 系统代理 协议栈 smart pause network route bypass system proxy stack',
    ))
      _ToolsEntry(
        _Glyph.network,
        copy('VPN 与智能暂停', 'VPN & smart pause'),
        const _NetworkItem(),
      ),
    if (searching &&
        system.isAndroid &&
        matches('${labels.accessControl} 应用范围 访问控制 access control apps'))
      link(
        _Glyph.network,
        labels.accessControl,
        labels.advancedConfig,
        const AccessView(),
      ),
  ];
  if (searching) {
    group(copy('当前运行', 'Current session'), current);
    group(copy('网络与解析', 'Network & DNS'), [
      ...basic,
      ...network,
      if (matches(
        '端口与监听 监听器 监听地址 入站 认证风险 实际端口 实际监听 通配地址 ports listeners inbound',
      ))
        link(
          _Glyph.runtime,
          copy('端口与监听', 'Ports & listeners'),
          copy('运行配置', 'Runtime config'),
          const RuntimeView(),
        ),
    ]);
    group(copy('代理与规则', 'Proxies & rules'), [
      if (matches(
        '代理与规则 出站与规则 当前出站 默认出站 指定出口 分流规则 兜底规则 空规则 只有节点 直连 规则链 匹配 无规则 MATCH DIRECT routing default route fallback',
      ))
        link(
          _Glyph.runtime,
          copy('出站与规则', 'Routing and rules'),
          copy('运行配置', 'Runtime config'),
          const RuntimeView(),
        ),
      for (final (title, path) in _protocolMatches(query, zh))
        link(_Glyph.runtime, title, path, RuntimeView(initialQuery: path)),
      ...advanced,
    ]);
    group(copy('覆写与修改', 'Overrides & edits'), edits);
  } else {
    group(copy('内核与覆写', 'Core & overrides'), [
      ...current,
      ...basic,
      ...advanced,
    ]);
    group(copy('Android 网络', 'Android network'), network);
  }
  group(copy('应用与维护', 'App & maintenance'), [
    if (matches(
      '${labels.application} 应用程序 启动 统计 自动更新 application startup usage statistics',
    ))
      _ToolsEntry(
        _Glyph.app,
        copy('启动与统计', 'Startup & usage'),
        const _SettingItem(),
      ),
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
      '${labels.backupAndRestore} 备份 恢复 出厂 文件 WebDAV backup restore reset file',
    ))
      _ToolsEntry(
        _Glyph.backup,
        'WebDAV / ${labels.file}',
        const _BackupItem(),
      ),
    if (system.isDesktop && matches(labels.hotkeyManagement))
      const _ToolsEntry(_Glyph.keyboard, null, _HotkeyItem()),
    if (developer && matches(labels.developerMode))
      const _ToolsEntry(_Glyph.developer, null, _DeveloperItem()),
    if (matches('${labels.about} 关于 版本 项目 更新 about version update'))
      _ToolsEntry(
        _Glyph.about,
        copy('版本与项目', 'Version & links'),
        const _InfoItem(),
      ),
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
      final name = switch (path) {
        'ipv6' => '内核 IPv6',
        'dns.ipv6' => 'DNS IPv6',
        _ => runtimeFieldNames[key] ?? '',
      };
      if (path.toLowerCase() == dottedQuery || name.toLowerCase() == query) {
        fields.insert(0, (path, name));
      } else if (matches('$path $name')) {
        fields.add((path, name));
      }
    }
  }
  if (fields.isNotEmpty) {
    if (items.isNotEmpty) items.add(const SizedBox(height: 8));
    heading(copy('运行配置字段', 'Runtime fields'));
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
                path,
                !zh || name.isEmpty ? null : name,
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
  advanced,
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
      case _Glyph.advanced:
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
