import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/ports_page.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

import 'config_page_harness.dart';

const _mixed = '混合代理端口';
const _separate = '独立 HTTP / SOCKS 端口';
const _accounts = '局域网认证账号';
const _controller = '本地控制端口';
const _lan = '允许局域网连接';
const _source = {
  'port': 7890,
  'socks-port': 7891,
  'allow-lan': true,
  'authentication': ['alice:secretOne', 'bob:secretTwo:trailingSecret'],
  'secret': 'controlSecret',
};

Map<String, dynamic> _fields(ProviderContainer container) =>
    container.read(configOverridesProvider).profiles[configTestScope]?.fields ?? const {};

Future<void> _press(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  if (target.hitTestable().evaluate().isEmpty) await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _edit(WidgetTester tester, String value, [int index = 0]) async {
  await tester.enterText(find.byType(TextField).at(index), value);
  await tester.pumpAndSettle();
}

void _dialog(WidgetTester tester, String title) {
  expect(tester.widget<CommonDialog>(find.byType(CommonDialog).last).title, title);
  expect(find.byType(SnackBar), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
}

bool _on(WidgetTester tester, String title) =>
    tester.widget<ConfigSwitchTile>(find.widgetWithText(ConfigSwitchTile, title)).value;

void _masked() {
  for (final secret in ['secretOne', 'secretTwo', 'trailingSecret', 'controlSecret', 'newSecret']) {
    expect(find.textContaining(secret, findRichText: true, skipOffstage: false), findsNothing);
  }
}

void main() {
  testWidgets('automatic allocation skips occupied ports and returning to 0 removes the local edit', (
    tester,
  ) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: _source);
    expect(find.text('自动 (7892)'), findsOneWidget);
    expect(find.text('mixed-port · 自动选择端口 7892'), findsOneWidget);
    expect(find.text('自动补全'), findsOneWidget);
    await _press(tester, _mixed);
    _dialog(tester, _mixed);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '0');
    for (final input in ['', '-5', '1023', '65536', '1e4', '0x1000', '7890', '7891']) {
      await _edit(tester, input);
      await _press(tester, '保存');
      _dialog(tester, _mixed);
      expect(_fields(c), isEmpty);
    }
    expect(find.textContaining('已用于 HTTP'), findsOneWidget);
    await _edit(tester, '65535');
    await _press(tester, '保存');
    expect(_fields(c), {'mixed-port': 65535});
    expect(find.text('已修改'), findsOneWidget);
    await _press(tester, _mixed);
    await _edit(tester, '0');
    await _press(tester, '保存');
    expect(find.text('已修改'), findsNothing);
    expect(find.text('自动 (7892)'), findsOneWidget);
    expect(c.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('explicit mixed port follows shared then profile values and can clear a shared edit', (
    tester,
  ) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: const {'mixed-port': 8000});
    expect(find.text('8000'), findsOneWidget);
    await _press(tester, '所有订阅');
    await _press(tester, _mixed);
    await _edit(tester, '1024');
    await _press(tester, '保存');
    expect(c.read(configOverridesProvider).global, {'mixed-port': 1024});
    await _press(tester, '当前订阅 · 日常线路');
    expect(find.text('共用设置'), findsOneWidget);
    await _press(tester, _mixed);
    await _edit(tester, '0');
    await _press(tester, '保存');
    expect(_fields(c), {'mixed-port': 0});
    await _press(tester, _mixed);
    await _edit(tester, '1024');
    await _press(tester, '保存');
    expect(_fields(c), isEmpty);
    await _press(tester, '所有订阅');
    await _press(tester, _mixed);
    await _press(tester, '清除覆写');
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(find.text('8000'), findsOneWidget);
  });

  testWidgets('independent ports validate together, support blank and reset as one row', (tester) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: const {'mixed-port': 8888});
    expect(find.text('未启用'), findsOneWidget);
    await _press(tester, _separate);
    _dialog(tester, _separate);
    expect(find.byType(TextField), findsNWidgets(2));
    for (final (i, label) in ['HTTP 端口 (port)', 'SOCKS 端口 (socks-port)'].indexed) {
      final field = find.byType(TextField).at(i);
      expect(tester.getBottomLeft(find.text(label)).dy, lessThan(tester.getTopLeft(field).dy));
      final decoration = tester.widget<TextField>(field).decoration!;
      expect(decoration.labelText, isNull);
      expect(decoration.hintText, isNull);
    }
    for (final (http, socks) in [
      ('80', '1080'),
      ('1080', '65536'),
      ('8888', ''),
      ('0', '8888'),
      ('1080', '1080'),
    ]) {
      await _edit(tester, http);
      await _edit(tester, socks, 1);
      await _press(tester, '保存');
      _dialog(tester, _separate);
      expect(_fields(c), isEmpty);
    }
    await _edit(tester, '8080');
    await _press(tester, '保存');
    expect(_fields(c), {'port': 8080, 'socks-port': 1080});
    expect(find.textContaining('HTTP 8080'), findsOneWidget);
    expect(find.textContaining('SOCKS 1080'), findsOneWidget);
    await _press(tester, '所有订阅');
    expect(find.text(_separate), findsOneWidget);
    await _press(tester, _mixed);
    await _edit(tester, '1080');
    await _press(tester, '保存');
    expect(find.textContaining('已用于 HTTP'), findsOneWidget);
    await _press(tester, '取消');
    await _press(tester, '当前订阅 · 日常线路');
    await tester.longPress(find.text(_separate));
    await tester.pumpAndSettle();
    expect(_fields(c), isEmpty);
    await _press(tester, _separate);
    await _edit(tester, '');
    await _edit(tester, '1080', 1);
    await _press(tester, '保存');
    expect(_fields(c), {'socks-port': 1080});
  });

  test('shared imports and edits allow standalone ports but reject credentials', () {
    const ports = {'port': 8080, 'socks-port': 1080};
    const accounts = ['alice:secretOne'];
    expect(globalAllowedKeys, isNot(contains('authentication')));
    expect(const ConfigOverrides.empty().setField('authentication', accounts).global, isEmpty);
    expect(
      ConfigOverrides.fromJson({
        'global': {...ports, 'authentication': accounts},
      }).global,
      ports,
    );
  });

  testWidgets('shared changes never copy untouched ports; profile edits take precedence', (tester) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: _source);
    await _press(tester, '所有订阅');
    await _press(tester, _separate);
    await _press(tester, '保存');
    expect(c.read(configOverridesProvider).global, isEmpty);
    await _press(tester, _separate);
    await _edit(tester, '18080');
    await _press(tester, '保存');
    expect(c.read(configOverridesProvider).global, {'port': 18080});
    await _press(tester, '当前订阅 · 日常线路');
    expect(find.text('共用设置'), findsOneWidget);
    await _press(tester, _separate);
    await _edit(tester, '11080', 1);
    await _press(tester, '保存');
    expect(_fields(c), {'socks-port': 11080});
    expect(find.text('已修改'), findsOneWidget);
    await _press(tester, '所有订阅');
    await _press(tester, _separate);
    await _edit(tester, '11080');
    await _press(tester, '保存');
    expect(find.textContaining('已被当前订阅使用'), findsOneWidget);
    await _edit(tester, '18080');
    await _edit(tester, '', 1);
    await _press(tester, '保存');
    expect(c.read(configOverridesProvider).global, {'port': 18080, 'socks-port': 0});
    await _press(tester, _separate);
    await _press(tester, '清除覆写');
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(_fields(c), {'socks-port': 11080});
  });

  testWidgets('shared HTTP conflicts with either shared or profile mixed ports', (tester) async {
    final edits = const ConfigOverrides.empty().setField('mixed-port', 8899, scope: configTestScope);
    final c = await mountConfigPage(
      tester,
      const PortsPage(),
      source: const {'mixed-port': 8080},
      edits: edits,
    );
    await _press(tester, '所有订阅');
    await _press(tester, _separate);
    for (final port in ['8080', '8899']) {
      await _edit(tester, port);
      await _press(tester, '保存');
      expect(find.textContaining('已用于混合代理'), findsOneWidget);
    }
    await _edit(tester, '8888');
    await _edit(tester, '1080', 1);
    await _press(tester, '保存');
    expect(c.read(configOverridesProvider).global, {'port': 8888, 'socks-port': 1080});
  });

  testWidgets('only masked credentials reach previews, lists and scoped YAML', (tester) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: _source);
    expect(find.text('alice · bob'), findsOneWidget);
    expect(find.text('2 个账号'), findsOneWidget);
    _masked();
    await _press(tester, _accounts);
    _dialog(tester, _accounts);
    expect(find.text('alice · ••••••'), findsOneWidget);
    expect(find.text('bob · ••••••'), findsOneWidget);
    _masked();
    await tester.tap(find.byTooltip('删除').first);
    await tester.pumpAndSettle();
    await _press(tester, '取消');
    expect(_fields(c), isEmpty);
    await _press(tester, 'YAML');
    _masked();
    final yaml = tester.widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog)).yaml;
    expect(loadYaml(yaml), {
      'mixed-port': 7892,
      'port': 7890,
      'socks-port': 7891,
      'allow-lan': true,
      'external-controller': '',
      'authentication': ['alice:••••••', 'bob:••••••'],
    });
    await _press(tester, '关闭');
    await _press(tester, '所有订阅');
    expect(find.text(_accounts), findsNothing);
    expect(find.textContaining('authentication'), findsNothing);
    await _press(tester, 'YAML');
    _masked();
    final shared = tester.widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog)).yaml;
    expect(loadYaml(shared), {
      'mixed-port': 7892,
      'port': 7890,
      'socks-port': 7891,
      'allow-lan': true,
      'external-controller': '',
    });
    expect(shared, isNot(contains('alice')));
    expect(shared, isNot(contains('bob')));
  });

  testWidgets('malformed accounts stay hidden and resetting restores the original list', (tester) async {
    final c = await mountConfigPage(
      tester,
      const PortsPage(),
      source: const {
        'allow-lan': true,
        'authentication': ['secretOne', 'alice:secretTwo'],
      },
      width: 320,
      scale: 1.2,
    );
    _masked();
    await _press(tester, 'YAML');
    _masked();
    final yaml = tester.widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog)).yaml;
    expect(loadYaml(yaml)['authentication'], ['••••••', 'alice:••••••']);
    await _press(tester, '关闭');
    await _press(tester, _accounts);
    _masked();
    await tester.tap(find.byTooltip('删除').last);
    await tester.pumpAndSettle();
    await _press(tester, '保存');
    expect(_fields(c)['authentication'], ['secretOne']);
    expect(find.textContaining('未设置认证账号'), findsOneWidget);
    await _press(tester, _accounts);
    await _press(tester, '恢复原值');
    expect(_fields(c), isEmpty);
    expect(find.text('2 个账号'), findsOneWidget);
    expect(find.textContaining('未设置认证账号'), findsNothing);
    _masked();
  });

  testWidgets('LAN warning, masked entry, account draft save and delete', (tester) async {
    final c = await mountConfigPage(tester, const PortsPage(), width: 320, dark: true);
    final warning = find.text('allow-lan · 未设置认证账号，同局域网设备可直接连接');
    expect(warning, findsNothing);
    await _press(tester, _lan);
    expect(_on(tester, _lan), isTrue);
    expect(warning, findsOneWidget);
    await _press(tester, _accounts);
    _dialog(tester, _accounts);
    expect(find.byType(CommonDialog), findsOneWidget);
    expect(find.text('添加账号'), findsNothing);
    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    bool hidden() => tester.widget<TextField>(find.byType(TextField).last).obscureText;
    expect(hidden(), isTrue);
    for (final (user, password) in [
      ('', 'abc'),
      ('a:b', 'abc'),
      ('a b', 'abc'),
      ('alice', ''),
      ('alice', 'a b'),
    ]) {
      await _edit(tester, user);
      await _edit(tester, password, 1);
      await _press(tester, '添加');
      _dialog(tester, _accounts);
    }
    await _edit(tester, 'newSecret:trailingSecret', 1);
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    expect(hidden(), isFalse);
    await tester.tap(find.byTooltip('隐藏密码'));
    await tester.pumpAndSettle();
    expect(hidden(), isTrue);
    await _press(tester, '添加');
    expect(find.text('alice · ••••••'), findsOneWidget);
    expect(find.byType(CommonDialog), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
    _masked();
    expect(_fields(c), {'allow-lan': true});
    await _press(tester, '保存');
    expect(_fields(c)['authentication'], ['alice:newSecret:trailingSecret']);
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(warning, findsNothing);
    _masked();
    await _press(tester, _accounts);
    await tester.tap(find.byTooltip('删除'));
    await tester.pumpAndSettle();
    await _press(tester, '保存');
    expect(warning, findsOneWidget);
    expect(_fields(c), {'allow-lan': true});
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline save rejects partial and duplicate accounts, then accepts a pending entry', (
    tester,
  ) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: _source);
    expect(find.textContaining('authentication ·'), findsOneWidget);
    await _press(tester, _accounts);
    await _edit(tester, 'alice');
    await _press(tester, '保存');
    expect(find.textContaining('用户名已存在'), findsOneWidget);
    expect(find.textContaining('请填写不含空格的密码'), findsOneWidget);
    await _edit(tester, 'carol');
    await _edit(tester, 'newSecret', 1);
    await _press(tester, '保存');
    expect(_fields(c)['authentication'], [
      'alice:secretOne',
      'bob:secretTwo:trailingSecret',
      'carol:newSecret',
    ]);
    expect(find.text('3 个账号'), findsOneWidget);
    _masked();
  });

  testWidgets('controller sanitizes unsafe addresses, then enables only loopback', (tester) async {
    final c = await mountConfigPage(
      tester,
      const PortsPage(),
      source: const {'external-controller': '0.0.0.0:8080'},
    );
    expect(find.textContaining('仅允许本机访问控制端口'), findsOneWidget);
    expect(_on(tester, _controller), isFalse);
    await _press(tester, _controller);
    expect(_fields(c)['external-controller'], '127.0.0.1:9090');
    expect(_on(tester, _controller), isTrue);
    await _press(tester, _controller);
    expect(_fields(c)['external-controller'], '');
    await _press(tester, '所有订阅');
    await _press(tester, _controller);
    expect(c.read(configOverridesProvider).global, {'external-controller': '127.0.0.1:9090'});
  });

  testWidgets('controller preserves a custom loopback port and LAN clear stays in scope', (tester) async {
    final edits = const ConfigOverrides.empty()
        .setField('mixed-port', 8383)
        .setField('allow-lan', true, scope: configTestScope)
        .setField('ipv6', true, scope: configTestScope)
        .setYamlPatch(configTestScope, 'log-level: info');
    final c = await mountConfigPage(
      tester,
      const PortsPage(),
      source: const {'external-controller': '127.0.0.1:9988'},
      edits: edits,
    );
    expect(_on(tester, _controller), isTrue);
    await _press(tester, _controller);
    expect(_fields(c)['external-controller'], '');
    await _press(tester, _controller);
    expect(_fields(c), isNot(contains('external-controller')));
    expect(_on(tester, _controller), isTrue);
    await _press(tester, '清空覆写');
    _dialog(tester, '清空覆写');
    expect(find.textContaining('当前订阅的端口与局域网覆写'), findsOneWidget);
    await _press(tester, '清空覆写');
    expect(_fields(c), {'ipv6': true});
    expect(c.read(configOverridesProvider).profiles[configTestScope]!.yamlPatch, 'log-level: info');
    expect(c.read(configOverridesProvider).global, {'mixed-port': 8383});
    await _press(tester, '所有订阅');
    await _press(tester, '清空覆写');
    expect(find.textContaining('所有订阅共用的端口与局域网覆写'), findsOneWidget);
    await _press(tester, '清空覆写');
    expect(c.read(configOverridesProvider).global, isEmpty);
    expect(_fields(c), {'ipv6': true});
  });

  testWidgets('no current profile exposes shared settings only', (tester) async {
    final c = await mountConfigPage(tester, const PortsPage(), selected: false, width: 320, scale: 1.3);
    expect(find.byType(ConfigScopeBar), findsNothing);
    expect(find.textContaining('当前未选择订阅'), findsOneWidget);
    expect(find.text(_separate), findsOneWidget);
    for (final hidden in [_accounts, 'YAML']) {
      expect(find.text(hidden), findsNothing);
    }
    await _press(tester, _lan);
    expect(c.read(configOverridesProvider).global, {'allow-lan': true});
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
