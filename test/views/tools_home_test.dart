import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/advanced_page.dart';
import 'package:fl_clash/views/config/ports_page.dart';
import 'package:fl_clash/views/config/dns_page.dart';
import 'package:fl_clash/views/config/network_page.dart';
import 'package:fl_clash/views/config/profile_overwrite_page.dart';
import 'package:fl_clash/views/config/traffic_rules_page.dart';
import 'package:fl_clash/views/mcp_settings.dart';
import 'package:fl_clash/views/tools_settings.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_settings_test.dart' show mountToolsHome;

const _groups = ['活动与日志', '网络与连接', '代理与分流', '应用与维护'];

Future<void> _search(WidgetTester tester, String text) async {
  if (find.byType(TextField).evaluate().isEmpty) {
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

void _expectGroups(Set<String> visible) {
  for (final group in _groups) {
    expect(
      find.text(group),
      visible.contains(group) ? findsOneWidget : findsNothing,
    );
  }
}

Future<void> _exitSearch(WidgetTester tester) async {
  await tester.tap(find.byTooltip('退出'));
  await tester.pumpAndSettle();
  expect(find.byType(TextField), findsNothing);
}

void main() {
  testWidgets('search capsule blocks app exit until back dismisses search', (
    tester,
  ) async {
    final container = await mountToolsHome(tester);
    final button = find.byType(ManagementButton);
    expect(tester.getSize(button), const Size.square(48));
    final lens = tester.widget<ManagementButton>(button).icon as CustomPaint;
    expect(lens.size, const Size.square(20));
    await _search(tester, ' JS ');
    expect(container.read(backBlockProvider), isTrue);
    expect(tester.widget<ToolEntry>(find.byType(ToolEntry)).title, '订阅覆写');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(backBlockProvider), isFalse);
    expect(find.byType(TextField), findsNothing);
    _expectGroups(_groups.toSet());
  });

  testWidgets(
    'four groups, shortcuts, static aliases and field names filter and clear',
    (tester) async {
      await mountToolsHome(tester, width: 320);
      _expectGroups(_groups.toSet());
      for (final name in ['请求', '连接', '资源', '日志']) {
        expect(
          find.descendant(
            of: find.byType(ToolsShortcuts),
            matching: find.text(name),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('配置管理'), findsNothing);
      expect(find.text('我的修改与 YAML'), findsNothing);
      for (final key in [
        'dns',
        ' nameserver ',
        'dns.fake-ip-range',
        'FAKE-IP',
        '域名解析策略',
      ]) {
        await _search(tester, key);
        _expectGroups({'网络与连接'});
        expect(find.text('DNS'), findsOneWidget);
        expect(find.text('网络与 VPN'), findsNothing);
      }
      await _search(tester, 'ipv6');
      _expectGroups({'网络与连接'});
      expect(find.text('DNS'), findsOneWidget);
      expect(find.text('网络与 VPN'), findsOneWidget);
      await _search(tester, '覆写');
      _expectGroups({'代理与分流'});
      expect(find.text('订阅覆写'), findsOneWidget);
      expect(find.text('覆写脚本'), findsNothing);
      for (final (key, title) in [
        for (final key in ['mode', 'rules', 'rule-providers', '代理模式'])
          (key, '流量与规则'),
        for (final key in [
          '脚本',
          'js',
          '覆写脚本',
          '附加规则',
          '订阅覆写',
          '全局附加规则',
          '覆写脚本库',
          'JavaScript',
          'Override scripts',
        ])
          (key, '订阅覆写'),
      ]) {
        await _search(tester, key);
        expect(tester.widget<ToolEntry>(find.byType(ToolEntry)).title, title);
      }
      for (final (key, title) in [
        for (final key in [
          'port',
          'mixed-port',
          'socks-port',
          'allow-lan',
          'authentication',
          'external-controller',
        ])
          (key, '端口与局域网'),
        for (final key in [
          ...advancedKeys,
          'appSettingProps.testUrl',
          'yaml',
          '源码',
          '覆写 yaml',
          '高级设置',
        ])
          (key, '高级设置'),
        ('应用范围', '分应用代理'),
        ('访问控制', '分应用代理'),
        ('备份', '备份与恢复'),
        for (final key in ['mcp', 'AI', 'agent', 'Codex', 'claude'])
          (key, 'MCP 服务'),
      ]) {
        await _search(tester, key);
        expect(find.widgetWithText(ToolEntry, title), findsOneWidget);
      }
      await _search(tester, '请求');
      _expectGroups({'活动与日志'});
      expect(
        tester
            .widget<ToolsShortcuts>(find.byType(ToolsShortcuts))
            .items
            .single
            .label,
        PageLabel.requests,
      );
      for (final key in ['热键', 'hotkey', 'nonexistent']) {
        await _search(tester, key);
        _expectGroups({});
        expect(find.text('没有匹配的工具'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      _expectGroups(_groups.toSet());
      expect(find.text('没有匹配的工具'), findsNothing);
      await _exitSearch(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'only public labels match and no previews run on mount, search or preference changes',
    (tester) async {
      var previews = 0;
      final edits = const ConfigOverrides.empty()
          .setField('dns.enable', true)
          .setField('authentication', [
            'sample:private-password',
          ], scope: '9:owner')
          .setYamlPatch('9:owner', 'global-ua: private-example')
          .setField('ipv6', true, scope: 'another:owner');
      final container = await mountToolsHome(
        tester,
        edits: edits,
        onPreview: () => previews++,
      );
      for (final hint in [
        '全部应用',
        'IPv6 · 嗅探 · VPN',
        '解析 · 覆写',
        '端口 · 局域网',
        '内核 · YAML 覆写',
        '规则 · 分流',
        '附加规则 · 脚本',
        '排障控制',
        '深色模式 · 色彩 · 图标',
        '应用设置',
        '版本 · 源码 · 许可',
      ]) {
        expect(find.text(hint), findsOneWidget);
      }
      expect(find.text('已改 3 项'), findsNothing);
      container
          .read(appSettingProvider.notifier)
          .update((s) => s.copyWith(testUrl: 'https://hidden.invalid'));
      for (final key in [
        '日常线路',
        'hidden.invalid',
        'private-password',
        'private-example',
        '已改 3 项',
      ]) {
        await _search(tester, key);
        expect(find.text('没有匹配的工具'), findsOneWidget);
      }
      await _exitSearch(tester);
      container
          .read(vpnSettingProvider.notifier)
          .update(
            (s) => s.copyWith(
              enable: false,
              accessControlProps: const AccessControlProps(
                enable: true,
                mode: AccessControlMode.acceptSelected,
              ),
            ),
          );
      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith(allowLan: true));
      await tester.pumpAndSettle();
      expect(find.text('仅代理'), findsNothing);
      expect(find.text('仅选中'), findsOneWidget);
      expect(find.text('局域网已开'), findsNothing);
      expect(container.read(configOverridesProvider), edits);
      expect(previews, 0);
    },
  );

  testWidgets(
    'DNS opens from search and keeps its static summary without a second preview',
    (tester) async {
      var previews = 0;
      await mountToolsHome(
        tester,
        onPreview: () => previews++,
        source: const {
          'dns': {
            'enable': true,
            'enhanced-mode': 'redir-host',
            'nameserver': ['1.1.1.1'],
          },
        },
      );
      await _search(tester, 'nameserver');
      expect(previews, 0);
      expect(find.text('Redir-Host'), findsNothing);
      await tester.tap(find.text('DNS'));
      await tester.pumpAndSettle();
      expect(find.byType(DnsPage), findsOneWidget);
      Navigator.pop(tester.element(find.byType(DnsPage)));
      await tester.pumpAndSettle();
      expect(find.text('Redir-Host'), findsNothing);
      expect(find.text('解析 · 覆写'), findsOneWidget);
      await _search(tester, 'fake-ip');
      await _exitSearch(tester);
      expect(previews, 1);
    },
  );

  testWidgets('unscoped DNS results never label another profile', (
    tester,
  ) async {
    final container = await mountToolsHome(tester, scope: null);
    final subscription = container.listen(effectiveConfigProvider, (_, _) {});
    await tester.pumpAndSettle();
    expect(find.text('自动补全'), findsNothing);
    subscription.close();
  });

  testWidgets('new destinations open directly from public search keys', (
    tester,
  ) async {
    await mountToolsHome(tester);
    for (final (key, title, type) in [
      ('authentication', '端口与局域网', PortsPage),
      ('yaml', '高级设置', AdvancedPage),
      ('mode', '流量与规则', TrafficRulesPage),
      ('附加规则', '订阅覆写', ProfileOverwritePage),
      ('脚本', '订阅覆写', ProfileOverwritePage),
      ('mcp', 'MCP 服务', McpSettingsPage),
    ]) {
      await _search(tester, key);
      await tester.tap(find.widgetWithText(ToolEntry, title));
      await tester.pumpAndSettle();
      expect(find.byType(type), findsOneWidget);
      Navigator.pop(tester.element(find.byType(type)));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('search opens NetworkPage directly even without a profile', (
    tester,
  ) async {
    await mountToolsHome(tester, scope: null);
    for (final key in ['VpnReceipt', 'vpnProps.ipv6']) {
      await _search(tester, key);
      _expectGroups({});
    }
    for (final key in [
      'skip-domain',
      'force-domain',
      '嗅探',
      'sniffer',
      'skip-src-address',
      'sniffer.enable',
      'Tailscale',
      'Tailnet',
      'MagicDNS',
      '随代理连接',
    ]) {
      await _search(tester, key);
      expect(find.text('网络与 VPN'), findsOneWidget);
      expect(find.byType(ToolEntry), findsOneWidget);
    }
    _expectGroups({'网络与连接'});
    await tester.tap(find.text('网络与 VPN'));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkPage), findsOneWidget);
    expect(find.text('网络与 VPN'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('VPN 接管（TUN）'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('VPN 接管（TUN）'), findsOneWidget);
    final top = tester.getTopLeft(find.text('Tailscale')).dy;
    expect(top, greaterThan(tester.getTopLeft(find.text('智能暂停')).dy));
    expect(top, lessThan(tester.getTopLeft(find.text('TUN 协议栈')).dy));
    Navigator.pop(tester.element(find.byType(NetworkPage)));
    await tester.pumpAndSettle();
    await _exitSearch(tester);
  });
}
