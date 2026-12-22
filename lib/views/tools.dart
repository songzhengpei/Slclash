import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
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
import 'config/advanced.dart';
import 'config/config.dart';
import 'config/config_dialogs.dart';
import 'config/dns_page.dart';
import 'config/my_overrides_page.dart';
import 'config/network.dart';
import 'config/override_labels.dart';
import 'developer.dart';
import 'hotkey.dart';
import 'theme.dart';
import 'tools_icons.dart';
import 'tools_settings.dart';
import 'tools_shortcuts.dart';

ToolGlyph _destination(String key) {
  if (key.startsWith('dns.') || key == 'hosts' || key == 'networkProps.appendSystemDns') return ToolGlyph.dns;
  if (key.startsWith('vpnProps.') ||
      key.startsWith('networkProps.') ||
      const {'ipv6', 'VpnReceipt', 'sniffer.enable', 'tun.stack'}.contains(key)) {
    return ToolGlyph.network;
  }
  return switch (key) {
    'rules' => ToolGlyph.advanced,
    'mode' => ToolGlyph.overrides,
    _ => ToolGlyph.config,
  };
}

// Search only public, static labels. Display hints can contain user data.
const _keywords = <ToolGlyph, List<String>>{
  ToolGlyph.network: ['网络与 VPN', '智能暂停', 'network', 'tun'],
  ToolGlyph.dns: ['域名解析', 'fakeip', 'redir-host', 'append-system-dns'],
  ToolGlyph.config: ['端口与局域网', '基本配置', '高级设置', 'ports', 'lan'],
  ToolGlyph.access: ['应用范围', '访问控制', '分应用', '白名单', '黑名单', 'access'],
  ToolGlyph.advanced: ['订阅覆写与脚本', '进阶配置', '附加规则', '分流', 'script'],
  ToolGlyph.overrides: ['我的修改与 YAML', '覆写', '生效配置', '订阅原文', '源码', 'override'],
  ToolGlyph.app: ['应用程序', '启动', '统计', 'app'],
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

  // Only retain a label and its scope. A weak listener neither creates a
  // preview nor keeps the auto-disposed pipeline alive after leaving DNS.
  ({String? scope, String? label})? dns;

  @override
  void initState() {
    super.initState();
    if (ref.exists(effectiveConfigProvider)) {
      dns = _dnsHint(ref.read(effectiveConfigProvider).asData?.value);
    }
    ref.listenManual(effectiveConfigProvider, (_, next) {
      final hint = _dnsHint(next.asData?.value);
      if (hint != dns) setState(() => dns = hint);
    }, weak: true);
  }

  ({String? scope, String? label})? _dnsHint(EffectiveConfig? config) {
    if (config == null) return null;
    final mode = config.field<dynamic>(['dns', 'enhanced-mode']);
    final label = mode.source == FieldSource.appDefault
        ? 'auto'
        : switch (mode.value) {
            'fake-ip' => 'Fake-IP',
            'redir-host' => 'Redir-Host',
            _ => null,
          };
    return (scope: config.scopeKey, label: label);
  }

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
    final fieldMatches = {
      if (query.isNotEmpty)
        for (final field in overrideLabels.entries)
          if (_matches(field.key) || _matches(field.value)) _destination(field.key),
    };
    void group(String title, List<ToolEntry> entries) {
      final matches = entries
          .where(
            (item) =>
                _matches(item.title) ||
                fieldMatches.contains(item.glyph) ||
                _keywords[item.glyph]!.any(_matches),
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

    final scope = ref.watch(overrideScopeProvider).asData?.value;
    final cached = scope != null && dns?.scope == scope ? dns?.label : null;
    final (vpn, access) = ref.watch(vpnSettingProvider.select((s) => (s.enable, s.accessControlProps)));
    final (lan, port) = ref.watch(patchClashConfigProvider.select((s) => (s.allowLan, s.mixedPort)));
    final network = copy('网络与 VPN', 'Network & VPN');
    group(copy('网络连接', 'Network connections'), [
      ToolEntry(
        ToolGlyph.network,
        network,
        vpn ? copy('VPN 模式', 'VPN mode') : copy('仅代理', 'Proxy only'),
        open(CommonScaffold(title: network, body: const NetworkListView())),
      ),
      ToolEntry(
        ToolGlyph.dns,
        'DNS',
        cached == 'auto' ? copy('自动补全', 'Auto') : cached,
        open(const DnsPage()),
      ),
      ToolEntry(
        ToolGlyph.config,
        copy('端口与局域网', 'Ports & LAN'),
        lan ? copy('局域网已开', 'LAN enabled') : '$port',
        open(const ConfigView()),
      ),
      ToolEntry(
        ToolGlyph.access,
        copy('应用范围', 'App access'),
        !access.enable
            ? copy('未启用', 'Off')
            : access.mode == AccessControlMode.acceptSelected
            ? copy('仅选中', 'Selected only')
            : copy('排除所选', 'Exclude selected'),
        open(const AccessView()),
      ),
    ]);
    group(copy('代理与分流', 'Proxy & routing'), [
      ToolEntry(
        ToolGlyph.advanced,
        copy('订阅覆写与脚本', 'Profile overrides & scripts'),
        copy('规则与脚本', 'Rules & scripts'),
        open(const AdvancedConfigView()),
      ),
    ]);
    final edits = ref.watch(configOverridesProvider);
    final local = edits.profiles[scope];
    final count = edits.global.length + (local?.fields.length ?? 0) + (local?.yamlPatch == null ? 0 : 1);
    group(copy('配置管理', 'Configuration'), [
      ToolEntry(
        ToolGlyph.overrides,
        copy('我的修改与 YAML', 'My changes & YAML'),
        count == 0 ? copy('查看源码', 'View source') : copy('已改 $count 项', '$count changed'),
        open(const MyOverridesPage()),
      ),
    ]);

    final (locale, developer) = ref.watch(appSettingProvider.select((s) => (s.locale, s.developerMode)));
    final mode = ref.watch(themeSettingProvider.select((s) => s.themeMode));
    group(copy('应用与维护', 'App & maintenance'), [
      ToolEntry(
        ToolGlyph.app,
        labels.application,
        copy('启动与统计', 'Startup & usage'),
        open(const ApplicationSettingView()),
      ),
      ToolEntry(ToolGlyph.theme, labels.theme, switch (mode) {
        ThemeMode.system => labels.auto,
        ThemeMode.light => labels.light,
        ThemeMode.dark => labels.dark,
      }, open(const ThemeView())),
      ToolEntry(ToolGlyph.language, labels.language, _localeLabel(locale), () => _chooseLanguage(locale)),
      ToolEntry(
        ToolGlyph.backup,
        labels.backupAndRestore,
        'WebDAV / ${labels.file}',
        open(const BackupAndRestore()),
      ),
      if (system.isDesktop)
        ToolEntry(ToolGlyph.keyboard, labels.hotkeyManagement, null, open(const HotKeyView())),
      if (developer) ToolEntry(ToolGlyph.developer, labels.developerMode, null, open(const DeveloperView())),
      ToolEntry(ToolGlyph.about, labels.about, copy('版本与项目', 'Version & links'), open(const AboutView())),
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
