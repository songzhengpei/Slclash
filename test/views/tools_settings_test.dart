import 'package:fl_clash/common/request.dart' show request;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/views/config/subscription_actions.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';

Future<ProviderContainer> mountTools(
  WidgetTester tester, {
  Widget? page,
  bool shortcuts = true,
  bool renewal = true,
  bool dark = false,
  bool blue = false,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
  SettingsRuntimeRecord? record,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 803);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWithBuild(
        (_, _) => [
          if (record != null)
            const Profile(id: 1, autoUpdateDuration: Duration(days: 1)),
        ],
      ),
      if (record != null) ...[
        activeScopeProvider.overrideWithValue('1/owner'),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        runtimeRecordProvider.overrideWithValue(record),
        isStartProvider.overrideWithValue(true),
        suspendProvider.overrideWithValue(false),
        runtimeOverridesProvider.overrideWithBuild(
          (_, _) => record.config.runtimeOverrides,
        ),
      ],
      scriptsProvider.overrideWithBuild((_, _) => Stream.value([])),
      globalRulesProvider.overrideWithBuild((_, _) => Stream.value([])),
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      moreToolsSelectorStateProvider.overrideWithValue(
        MoreToolsSelectorState(
          navigationItems: [
            if (shortcuts)
              for (final label in [
                PageLabel.requests,
                PageLabel.connections,
                PageLabel.resources,
                PageLabel.logs,
              ])
                NavigationItem(
                  label: label,
                  icon: const Icon(Icons.list),
                  builder: (_) => Scaffold(body: Text('opened ${label.name}')),
                ),
          ],
        ),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = blue
      ? dark
            ? StaticThemeSpec.blueWhiteDark
            : StaticThemeSpec.blueWhiteLight
      : dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: locale,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: page ?? ToolsView(renewal: renewal),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder resultNamed(String text) =>
    find.descendant(of: find.byType(ListView), matching: find.text(text));

Future<void> searchTools(WidgetTester tester, String query) async {
  if (find.byType(TextField).evaluate().isEmpty) {
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.byType(TextField), query);
  await tester.pumpAndSettle();
}

SettingsRuntimeRecord _submitted({
  String scope = '1/owner',
  bool hasProviders = false,
}) {
  final data = <String, dynamic>{
    'dns': {'enable': true, 'enhanced-mode': 'fake-ip'},
    'allow-lan': false,
    'mixed-port': 7895,
    if (hasProviders)
      'proxy-providers': {
        'private': {'type': 'inline'},
      },
    'log-level': 'info',
    'proxies': List.filled(32, {'name': 'PRIVATE_NODE'}),
    'proxy-groups': List.filled(6, {'name': 'PRIVATE_GROUP'}),
    'rules': List.filled(148, 'DOMAIN,private.invalid,DIRECT'),
  };
  final edits = {
    'global': {
      '["ipv6"]': {'set': true},
    },
    '1/owner': {
      '["mode"]': {'set': 'rule'},
      '["log-level"]': {'set': 'info'},
    },
  };
  return SettingsRuntimeRecord(
    Config.realFromJson(
      null,
    ).copyWith(currentProfileId: 1, runtimeOverrides: edits),
    '',
    document: RuntimeDocument(
      RuntimeInput((source: data, normalized: data), edits, scope),
      data,
      data,
      {},
      false,
      false,
    ),
  );
}

void main() {
  configureAuditFonts();
  testWidgets('single category rows replace duplicated core entry points', (
    tester,
  ) async {
    await mountTools(tester);
    expect(find.byType(ToolsShortcuts), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('运行工具')).dx,
      tester.getTopLeft(find.text('网络连接')).dx,
    );
    expect(
      tester.getTopLeft(find.text('运行工具')).dy -
          tester.getTopLeft(find.byType(ListView)).dy,
      12,
    );
    expect(find.byType(SurgeListSurface), findsNWidgets(4));
    for (final obsolete in [
      '运行配置',
      '运行差异',
      '基本配置',
      '进阶配置',
      '内核与覆写',
      'Android 网络',
      '开发者模式',
      'WebDAV / 文件',
      '启动与统计',
      '来源与预设',
    ]) {
      expect(find.text(obsolete), findsNothing);
    }
    final entries = [
      '运行工具',
      '网络连接',
      '网络与 VPN',
      'DNS',
      '端口与局域网',
      '应用范围',
      '代理与分流',
      '节点',
      '策略组',
      '规则',
      '订阅覆写与脚本',
      '更多设置',
      '高级设置',
      '我的修改',
      '应用与维护',
      '应用程序',
      '主题',
      '语言',
      '备份与恢复',
      '关于',
    ];
    double y = 0;
    for (final title in entries) {
      final target = find.text(title);
      expect(target, findsOneWidget);
      final rect = tester.getRect(target);
      expect(rect.top, greaterThan(y));
      y = rect.bottom;
    }
    await tester.ensureVisible(find.text('关于'));
    await tester.pumpAndSettle();
    expect(find.text('关于').hitTestable(), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'only public session summaries and editable device preferences are visible, dark=$dark',
      (tester) async {
        final c = await mountTools(tester, dark: dark, record: _submitted());
        for (final text in [
          '32 个',
          '6 组',
          '148 条',
          '局域网已关闭',
          'Fake-IP',
          '日志 · 常规',
          '2 项',
          '标准',
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        for (final secret in ['PRIVATE', 'private.invalid', '7895']) {
          expect(find.textContaining(secret), findsNothing);
        }
        final mode = dark ? 'dark' : 'light';
        await captureAudit(tester, 'tools-$mode');
        await tester.ensureVisible(find.text('关于'));
        await tester.pumpAndSettle();
        await captureAudit(tester, 'tools-$mode-bottom');
        c.read(isSmartStoppedProvider.notifier).set(true);
        await tester.pumpAndSettle();
        expect(find.text('32 个'), findsNothing);
        expect(find.text('Fake-IP'), findsNothing);
        expect(find.text('2 项'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'do not show a partial node total when a provider supplies additional nodes',
    (tester) async {
      await mountTools(tester, record: _submitted(hasProviders: true));
      expect(find.text('32 个'), findsNothing);
      expect(find.text('6 组'), findsOneWidget);
      expect(find.text('局域网已关闭'), findsOneWidget);
    },
  );
  testWidgets('another owner cannot populate the current tools index', (
    tester,
  ) async {
    await mountTools(tester, record: _submitted(scope: '1/replaced'));
    expect(find.text('32 个'), findsNothing);
    expect(find.text('Fake-IP'), findsNothing);
    await searchTools(tester, 'PRIVATE_NODE');
    expect(find.text('没有匹配的工具或字段'), findsOneWidget);
  });
  testWidgets(
    'empty shortcuts collapse; provider changes update labels and developer visibility',
    (tester) async {
      final container = await mountTools(tester, shortcuts: false);
      expect(find.byType(ToolsShortcuts), findsNothing);
      expect(find.text('运行工具'), findsNothing);
      expect(
        tester.getTopLeft(find.text('网络连接')).dy -
            tester.getTopLeft(find.byType(ListView)).dy,
        8,
      );
      expect(find.text('默认'), findsOneWidget);
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) => state.copyWith(locale: 'zh_CN', developerMode: true),
          );
      container
          .read(themeSettingProvider.notifier)
          .update((state) => state.copyWith(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();
      expect(find.text('中文简体'), findsOneWidget);
      expect(find.text('开发者模式'), findsOneWidget);
      expect(find.text('深色'), findsOneWidget);
      expect(
        tester.getCenter(find.text('开发者模式')).dy,
        lessThan(tester.getCenter(find.text('关于')).dy),
      );
      expect(find.byIcon(SurgeIcons.expand), findsOneWidget);
    },
  );

  testWidgets(
    'settings continue to open the existing destination and locale picker',
    (tester) async {
      final container = await mountTools(tester);
      await tester.tap(find.text('订阅覆写与脚本'));
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionActionsView), findsOneWidget);
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('英语'));
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, startsWith('en'));
      expect(find.text('英语'), findsOneWidget);
      await tester.ensureVisible(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, startsWith('en'));
      await tester.ensureVisible(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('默认').last);
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, isNull);
    },
  );

  testWidgets(
    'large English labels reflow and last item can scroll above the nav',
    (tester) async {
      await mountTools(
        tester,
        width: 320,
        scale: 1.8,
        dark: true,
        locale: const Locale('en'),
      );
      expect(find.text('Runtime tools'), findsOneWidget);
      expect(find.text('Network'), findsOneWidget);
      await tester.fling(find.byType(ListView), const Offset(0, -1400), 2200);
      await tester.pumpAndSettle();
      expect(find.text('App & maintenance'), findsOneWidget);
      expect(find.text('WebDAV / File'), findsNothing);
      expect(find.text('About').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('runtime filters open directly and return to tools', (
    tester,
  ) async {
    await mountTools(tester);
    await searchTools(tester, '运行差异');
    await tester.tap(resultNamed('运行差异'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RuntimeView>(find.byType(RuntimeView)).initialFilter,
      RuntimeFilter.differences,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(resultNamed('运行差异'), findsOneWidget);
  });

  testWidgets(
    'Broad searches use readable names and reserve paths for exact matches',
    (tester) async {
      await mountTools(tester);
      await searchTools(tester, 'DNS');
      expect(find.text('相关设置'), findsOneWidget);
      expect(resultNamed('DNS'), findsOneWidget);
      expect(resultNamed('域名解析'), findsNothing);
      expect(find.textContaining(RegExp(r'^dns\.')), findsNothing);
      await captureAudit(tester, 'tools-dns-search');
      await searchTools(tester, 'IPv6');
      expect(resultNamed('代理 IPv6'), findsOneWidget);
      expect(resultNamed('DNS IPv6'), findsOneWidget);
      expect(find.text('dns.ipv6'), findsNothing);
      expect(find.text('ipv6'), findsNothing);
      await captureAudit(tester, 'tools-ipv6-search');
      await searchTools(tester, '内核 IPv6');
      expect(resultNamed('代理 IPv6'), findsOneWidget);
    },
  );

  testWidgets(
    'search opens runtime fields and filter targets and keeps the query on return',
    (tester) async {
      final container = await mountTools(tester);
      final settings = container.read(appSettingProvider);
      await searchTools(tester, '  DNS.IPV6 ');
      expect(find.text('DNS IPv6'), findsOneWidget);
      expect(find.text('开启'), findsNothing);
      await tester.tap(find.text('dns.ipv6'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RuntimeView>(find.byType(RuntimeView)).initialQuery,
        'dns.ipv6',
      );
      expect(find.textContaining('请先在配置页选择订阅'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('DNS IPv6'), findsOneWidget);
      await searchTools(tester, '混合端口');
      expect(resultNamed('混合端口'), findsOneWidget);
      expect(find.text('mixed-port'), findsNothing);
      for (final (text, filter) in [
        ('已存覆写', RuntimeFilter.overrides),
        ('订阅已提供', RuntimeFilter.supplied),
        ('默认与补全', RuntimeFilter.additions),
      ]) {
        await searchTools(tester, text);
        await tester.tap(resultNamed(text));
        await tester.pumpAndSettle();
        expect(
          tester.widget<RuntimeView>(find.byType(RuntimeView)).initialFilter,
          filter,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('退出'));
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider), settings);
    },
  );

  testWidgets(
    'search routes shortcuts and settings without exposing hidden tools',
    (tester) async {
      await mountTools(tester);
      await searchTools(tester, '开发者');
      expect(find.text('没有匹配的工具或字段'), findsOneWidget);
      await searchTools(tester, '请求');
      await tester.tap(resultNamed('请求'));
      await tester.pumpAndSettle();
      expect(find.text('opened requests'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '脚本');
      await tester.tap(resultNamed('脚本'));
      await tester.pumpAndSettle();
      expect(find.byType(ScriptsView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '规则');
      await tester.tap(resultNamed('附加规则'));
      await tester.pumpAndSettle();
      expect(find.byType(AddedRulesView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '进阶配置');
      await tester.tap(find.text('订阅覆写与脚本').first);
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionActionsView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '智能暂停');
      expect(find.text('网络与 VPN'), findsOneWidget);
      expect(find.text('基本配置'), findsNothing);
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('运行工具'), findsOneWidget);
      await tester.tap(find.byTooltip('退出'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets(
    'task aliases point to one visible destination, including Android app scope',
    (tester) async {
      await mountTools(tester);
      for (final (query, title) in [
        ('关于', '关于'),
        ('分应用代理', '应用范围'),
        ('访问控制', '应用范围'),
        ('绕过应用', '应用范围'),
        ('VPN 白名单', '应用范围'),
        ('暂停应用', '网络与 VPN'),
        ('重置', '备份与恢复'),
        ('应用图标', '主题'),
        ('配置脚本', '脚本'),
        ('全局附加规则', '附加规则'),
      ]) {
        await searchTools(tester, query);
        expect(resultNamed(title), findsOneWidget, reason: query);
      }
      for (final (query, label) in [
        ('请求记录', PageLabel.requests),
        ('访问记录', PageLabel.requests),
        ('运行日志', PageLabel.logs),
        ('GeoIP', PageLabel.resources),
        ('地区数据', PageLabel.resources),
        ('连接详情', PageLabel.connections),
        ('断开', PageLabel.connections),
      ]) {
        await searchTools(tester, query);
        final shortcuts = tester.widget<ToolsShortcuts>(
          find.byType(ToolsShortcuts),
        );
        expect(shortcuts.items.single.label, label);
      }
      await searchTools(tester, '检查更新');
      expect(
        resultNamed('关于'),
        request.updates.enabled ? findsOneWidget : findsNothing,
      );
      await searchTools(tester, '体检');
      expect(find.byType(ToolsShortcuts), findsNothing);
    },
  );
  testWidgets('T01 tasks use existing pages and return with the query intact', (
    tester,
  ) async {
    final container = await mountTools(tester);
    final original = container.read(configProvider);
    for (final (query, result, section) in [
      ('自动端口', '端口与局域网', RuntimeSection.ports),
      ('基本配置', '端口与局域网', RuntimeSection.ports),
      ('AAAA', 'DNS', RuntimeSection.dns),
      ('默认出站', '规则', RuntimeSection.rules),
      ('流量去向', '规则', RuntimeSection.rules),
      ('出站与规则', '规则', RuntimeSection.rules),
      ('通配地址', '端口与局域网', RuntimeSection.ports),
      ('建立回执', '网络与 VPN', RuntimeSection.network),
      ('我的修改', '我的修改', RuntimeSection.edits),
      ('进阶配置', '高级设置', RuntimeSection.advanced),
      ('节点', '节点', RuntimeSection.nodes),
      ('策略组', '策略组', RuntimeSection.groups),
      ('YAML', '全部字段', null),
      ('上一版', '运行差异', null),
    ]) {
      await searchTools(tester, query);
      await tester.tap(resultNamed(result));
      await tester.pumpAndSettle();
      final view = tester.widget<RuntimeView>(find.byType(RuntimeView));
      expect(view.section, section);
      expect(view.initialFields, query == 'YAML');
      expect(
        view.initialFilter,
        query == '上一版' ? RuntimeFilter.differences : RuntimeFilter.all,
      );
      expect(find.textContaining('请先在配置页选择订阅'), findsOneWidget);
      if (section == RuntimeSection.network) {
        expect(find.text('手机 VPN 与智能暂停'), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(resultNamed(result), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        query,
      );
    }
    await tester.tap(find.byTooltip('退出'));
    await tester.pumpAndSettle();
    expect(container.read(configProvider), original);
  });

  testWidgets(
    'T01 public protocol templates and YAML aliases never index dynamic keys',
    (tester) async {
      await mountTools(tester);
      for (final (query, result, path) in [
        ('VLESS uuid', 'VLESS · 节点', 'proxies'),
        ('监听器 hy2', 'HYSTERIA2 · 监听器', 'listeners'),
        ('WG', 'WIREGUARD · 节点', 'proxies'),
        ('proxy-groups.url-test', 'URL-TEST · 代理组', 'proxy-groups'),
        ('proxies/*/uuid', 'proxies.*.uuid', 'proxies'),
        ('DNS/IPV6', 'dns.ipv6', 'dns.ipv6'),
      ]) {
        await searchTools(tester, query);
        await tester.tap(resultNamed(result));
        await tester.pumpAndSettle();
        expect(
          tester.widget<RuntimeView>(find.byType(RuntimeView)).initialQuery,
          path,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(resultNamed(result), findsOneWidget);
      }
      await searchTools(tester, 'VLESS');
      expect(resultNamed('VLESS · 节点'), findsOneWidget);
      expect(resultNamed('VLESS · 监听器'), findsOneWidget);
      for (final query in [
        'proxies.SYNTHETIC_PRIVATE.uuid',
        'private.example.invalid',
        'hy2 SYNTHETIC_PRIVATE',
      ]) {
        await searchTools(tester, query);
        expect(find.text('没有匹配的工具或字段'), findsOneWidget);
      }
    },
  );

  for (final blue in [false, true]) {
    for (final dark in [false, true]) {
      testWidgets(
        '320 dp at 180% keeps tools usable with keyboard, blue=$blue dark=$dark',
        (tester) async {
          await mountTools(
            tester,
            width: 320,
            scale: 1.8,
            blue: blue,
            dark: dark,
          );
          expect(
            tester.getCenter(find.text('DNS')).dy,
            greaterThan(tester.getCenter(find.text('网络与 VPN')).dy),
          );
          await tester.fling(
            find.byType(ListView),
            const Offset(0, -1400),
            2200,
          );
          await tester.pumpAndSettle();
          expect(find.text('关于').hitTestable(), findsOneWidget);
          await searchTools(tester, 'DNS IPv6');
          tester.view.viewInsets = const FakeViewPadding(bottom: 320);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          expect(resultNamed('DNS IPv6').hitTestable(), findsOneWidget);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('退出'));
          await tester.pumpAndSettle();
          expect(find.text('关于').hitTestable(), findsOneWidget);
        },
      );
    }
  }

  testWidgets(
    'language picker shows supported fallback without rewriting a saved variant on cancel',
    (tester) async {
      final container = await mountTools(
        tester,
        locale: const Locale('en'),
        dark: true,
        blue: true,
      );
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(locale: 'zh_TW'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -440));
      await tester.pumpAndSettle();
      expect(find.text('Simplified Chinese'), findsOneWidget);
      await tester.ensureVisible(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.text('English').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, 'zh_TW');
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(locale: 'fr_FR'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
    },
  );

  testWidgets('legacy layout is still the default outside Profile', (
    tester,
  ) async {
    await mountTools(tester, renewal: false);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('网络连接'), findsOneWidget);
    expect(find.text('进阶配置'), findsNothing);
    expect(find.byType(ToolsShortcuts), findsNothing);
    expect(find.text('运行工具'), findsNothing);
  });
}
