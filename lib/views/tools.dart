import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'about.dart';
import 'access.dart';
import 'application_setting.dart';
import 'backup_and_restore.dart';
import 'config/advanced_page.dart';
import 'config/config_dialogs.dart';
import 'config/dns_page.dart';
import 'config/network_page.dart';
import 'config/override_labels.dart';
import 'config/ports_page.dart';
import 'config/profile_overwrite_page.dart';
import 'config/rules.dart';
import 'config/scripts.dart';
import 'config/traffic_rules_page.dart';
import 'developer.dart';
import 'hotkey.dart';
import 'mcp_settings.dart';
import 'theme.dart';
import 'tools_icons.dart';
import 'tools_settings.dart';
import 'tools_shortcuts.dart';

ToolGlyph _destination(String key) {
  if (key.startsWith('dns.') || key == 'hosts' || key == 'networkProps.appendSystemDns') return ToolGlyph.dns;
  if (key.startsWith('vpnProps.') ||
      key.startsWith('networkProps.') ||
      key.startsWith('sniffer.') ||
      const {'ipv6', 'tun.stack'}.contains(key)) {
    return ToolGlyph.network;
  }
  if (advancedKeys.contains(key) || key == 'appSettingProps.testUrl') return ToolGlyph.advancedSettings;
  return switch (key) {
    'mode' || 'rules' || 'rule-providers' => ToolGlyph.traffic,
    _ => ToolGlyph.config,
  };
}

// Search only public, static labels. Display hints can contain user data.
const _keywords = <ToolGlyph, List<String>>{
  ToolGlyph.network: ['网络与 VPN', '智能暂停', 'network', 'tun'],
  ToolGlyph.dns: ['域名解析', 'fakeip', 'redir-host', 'append-system-dns'],
  ToolGlyph.config: ['端口与局域网', '基本配置', 'ports', 'lan'],
  ToolGlyph.access: ['分应用代理', '应用范围', '访问控制', '分应用', '白名单', '黑名单', 'access'],
  ToolGlyph.traffic: ['流量与规则', '分流规则', '规则集', '默认出口', 'traffic', 'rule-providers'],
  ToolGlyph.overwrite: ['订阅覆写', '标准规则', '自定义组', 'profile overrides'],
  ToolGlyph.addedRules: ['附加规则', 'added rules'],
  ToolGlyph.scripts: ['覆写脚本', 'script', 'js'],
  ToolGlyph.advancedSettings: ['高级设置', 'yaml', '源码', '覆写 yaml', 'advanced', '内核参数'],
  ToolGlyph.app: ['应用程序', '启动', '统计', 'app'],
  ToolGlyph.mcp: ['mcp', 'ai', 'agent', 'codex', 'claude', 'cursor', 'antigravity'],
  ToolGlyph.theme: ['主题', '外观', '深色', 'theme'],
  ToolGlyph.language: ['语言', 'language'],
  ToolGlyph.backup: ['备份与恢复', '还原', 'webdav', 'backup', 'restore'],
  ToolGlyph.keyboard: ['热键', 'hotkey'],
  ToolGlyph.developer: ['开发者选项', 'developer'],
  ToolGlyph.about: ['关于', '版本', 'about'],
};

const _shortcuts = {
  PageLabel.requests: '请求',
  PageLabel.connections: '连接',
  PageLabel.resources: '资源',
  PageLabel.logs: '日志',
};

class ToolsView extends ConsumerStatefulWidget {
  const ToolsView({super.key});

  @override
  ConsumerState<ToolsView> createState() => _ToolViewState();
}

class _ToolViewState extends ConsumerState<ToolsView> {
  String query = '';
  late final search = AppBarSearchState(
    onSearch: (value) => setState(() => query = value.trim().toLowerCase()),
  );

  void _chooseLanguage(String? current) {
    final labels = context.appLocalizations;
    globalState.showCommonDialog<void>(
      context: context,
      child: ConfigOptionDialog<String>(
        title: labels.language,
        options: [
          (labels.defaultText, settingsText(context, '跟随系统语言', 'Use device language'), ''),
          for (final locale in AppLocalizations.delegate.supportedLocales)
            (_localeLabel(locale.toString()), locale.toLanguageTag(), locale.toString()),
        ],
        selected: current ?? '',
        onSelect: (selected) => ref
            .read(appSettingProvider.notifier)
            .update((s) => s.copyWith(locale: selected.isEmpty ? null : selected)),
      ),
    );
  }

  String _localeLabel(String? locale) {
    final labels = context.appLocalizations;
    if (locale == null || locale.isEmpty) return labels.defaultText;
    return switch (utils.getLocaleForString(locale)?.languageCode) {
      'zh' => labels.zh_CN,
      'en' => labels.en,
      _ => labels.defaultText,
    };
  }

  bool _matches(String text) => text.toLowerCase().contains(query);

  @override
  Widget build(BuildContext context) {
    final labels = context.appLocalizations;
    String copy(String zh, String en) => settingsText(context, zh, en);
    VoidCallback open(Widget page) =>
        () => showExtend(context, builder: (_) => page);
    final groups = <Widget>[];
    // Exact routing keys should not also match dns.respect-rules or enhanced-mode.
    final exact = const {'mode', 'rules', 'rule-providers'}.contains(query);
    final fieldMatches = {
      if (exact) _destination(query),
      if (!exact && query.isNotEmpty && query != 'dns')
        for (final field in overrideLabels.entries)
          if (_matches(field.key) || _matches(field.value)) _destination(field.key),
    };
    void group(String title, List<ToolEntry> entries) {
      final matches = entries
          .where(
            (item) => fieldMatches.contains(item.glyph) ||
                (!exact && (_matches(item.title) || _keywords[item.glyph]!.any(_matches))),
          )
          .toList();
      if (matches.isEmpty) return;
      groups.add(ToolsGroup(title: title, entries: matches, top: groups.isEmpty ? 0 : 16));
    }

    final items = ref
        .watch(moreToolsSelectorStateProvider)
        .navigationItems
        .where(
          (item) =>
              _matches(Intl.message(item.label.name)) ||
              _matches(item.label.name) ||
              _matches(_shortcuts[item.label] ?? ''),
        )
        .toList();
    if (items.isNotEmpty) {
      groups.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 7),
          child: Text(
            copy('运行工具', 'Runtime tools'),
            style: context.typography.sectionTitle.copyWith(color: SurgeTheme.of(context).textSecondary),
          ),
        ),
      );
      groups.add(ToolsShortcuts(items: items));
    }

    final access = ref.watch(vpnSettingProvider.select((s) => s.accessControlProps));
    final network = copy('网络与 VPN', 'Network & VPN');
    group(copy('网络连接', 'Network connections'), [
      ToolEntry(
        ToolGlyph.network,
        network,
        copy('IPv6 · 嗅探 · VPN', 'IPv6 · Sniffing · VPN'),
        open(const NetworkPage()),
      ),
      ToolEntry(
        ToolGlyph.dns,
        'DNS',
        copy('解析 · 策略 · Hosts', 'Resolver · Policy · Hosts'),
        open(const DnsPage()),
      ),
      ToolEntry(
        ToolGlyph.config,
        copy('端口与局域网', 'Ports & LAN'),
        copy('代理端口 · 局域网 · 认证', 'Ports · LAN · Auth'),
        open(const PortsPage()),
      ),
      ToolEntry(
        ToolGlyph.access,
        copy('分应用代理', 'Per-app proxy'),
        !access.enable
            ? copy('全部应用', 'All apps')
            : access.mode == AccessControlMode.acceptSelected
            ? copy('仅选中', 'Selected only')
            : copy('排除所选', 'Exclude selected'),
        open(const AccessView()),
      ),
    ]);
    group(copy('代理与分流', 'Proxy & routing'), [
      ToolEntry(
        ToolGlyph.traffic,
        copy('流量与规则', 'Traffic & rules'),
        copy('模式 · 分流规则 · 规则集', 'Mode · Rules · Rule sets'),
        open(const TrafficRulesPage()),
      ),
      ToolEntry(
        ToolGlyph.overwrite,
        copy('订阅覆写', 'Profile overrides'),
        copy('标准规则 · 自定义组 · 绑定脚本', 'Rules · Groups · Script'),
        open(const ProfileOverwritePage()),
      ),
      ToolEntry(
        ToolGlyph.addedRules,
        copy('附加规则', 'Added rules'),
        copy('全局共用附加规则', 'Shared rules for all profiles'),
        open(const AddedRulesView()),
      ),
      ToolEntry(
        ToolGlyph.scripts,
        copy('覆写脚本', 'Override scripts'),
        copy('管理 JS 覆写脚本', 'Manage JS override scripts'),
        open(const ScriptsView()),
      ),
      ToolEntry(
        ToolGlyph.advancedSettings,
        copy('高级设置', 'Advanced'),
        copy('内核参数 · 配置 YAML', 'Core options · Config YAML'),
        open(const AdvancedPage()),
      ),
    ]);
    final (locale, developer) = ref.watch(appSettingProvider.select((s) => (s.locale, s.developerMode)));
    final mode = ref.watch(themeSettingProvider.select((s) => s.themeMode));
    group(copy('应用与维护', 'App & maintenance'), [
      ToolEntry(
        ToolGlyph.app,
        labels.application,
        copy('启动 · 流量统计 · 清理', 'Startup · Traffic · Cache'),
        open(const ApplicationSettingView()),
      ),
      ToolEntry(ToolGlyph.theme, labels.theme, switch (mode) {
        ThemeMode.system => copy('跟随系统', 'System'),
        ThemeMode.light => labels.light,
        ThemeMode.dark => labels.dark,
      }, open(const ThemeView())),
      ToolEntry(ToolGlyph.language, labels.language, switch (utils.getLocaleForString(locale)?.languageCode) {
        'zh' => '简体中文',
        'en' => 'English',
        _ => copy('跟随系统', 'System'),
      }, () => _chooseLanguage(locale)),
      ToolEntry(
        ToolGlyph.backup,
        labels.backupAndRestore,
        copy('WebDAV · 本地导入导出', 'WebDAV · Local files'),
        open(const BackupAndRestore()),
      ),
      ToolEntry(
        ToolGlyph.mcp,
        copy('AI / MCP 服务', 'AI / MCP service'),
        copy('桌面接入 · 排障与控制', 'Desktop access · Diagnostics'),
        open(const McpSettingsPage()),
      ),
      if (system.isDesktop)
        ToolEntry(ToolGlyph.keyboard, labels.hotkeyManagement, null, open(const HotKeyView())),
      if (developer)
        ToolEntry(
          ToolGlyph.developer,
          copy('开发者选项', 'Developer options'),
          copy('调试与日志工具', 'Diagnostics & tools'),
          open(const DeveloperView()),
        ),
      ToolEntry(ToolGlyph.about, labels.about, copy('版本 · 源码 · 许可', 'Version · Source · License'), open(const AboutView())),
    ]);
    return CommonScaffold(
      backgroundColor: SurgeTheme.of(context).background,
      title: labels.tools,
      titleVariant: SlAppBarTitleVariant.root,
      searchState: search,
      body: groups.isEmpty
          ? NullStatus(
              renewed: true,
              emptyIcon: SurgeIcons.search,
              label: copy('没有匹配的工具', 'No matching tools'),
              description: copy('试试其他名称或配置键名', 'Try another name or configuration key'),
            )
          : ListView(
              key: query.isEmpty ? toolsStoreKey : ValueKey(query),
              padding: EdgeInsets.only(top: 8, bottom: SurgeBottomNavLayout.mainPageBottomPadding(context)),
              children: groups,
            ),
    );
  }
}
