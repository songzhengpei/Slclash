import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/config_hierarchy.dart';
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
    container.read(configOverridesProvider).profiles[configTestScope]?.fields ??
    const {};

Future<void> _press(WidgetTester tester, String text) async {
  final target = text == '添加' ? find.byTooltip(text) : find.text(text).last;
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _edit(WidgetTester tester, String value, [int index = 0]) async {
  await tester.enterText(find.byType(TextField).at(index), value);
  await tester.pumpAndSettle();
}

void _dialog(WidgetTester tester, String title) {
  if (title == _accounts) {
    expect(
      tester.widget<ConfigAddDialog>(find.byType(ConfigAddDialog)).title,
      title,
    );
  } else {
    expect(
      tester.widget<CommonDialog>(find.byType(CommonDialog).last).title,
      title,
    );
  }
  expect(find.byType(SnackBar), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
}

bool _on(WidgetTester tester, String title) => tester
    .widget<ConfigSwitchTile>(find.widgetWithText(ConfigSwitchTile, title))
    .value;

void _masked() {
  for (final secret in [
    'secretOne',
    'secretTwo',
    'trailingSecret',
    'controlSecret',
    'newSecret',
  ]) {
    expect(
      find.textContaining(secret, findRichText: true, skipOffstage: false),
      findsNothing,
    );
  }
}

void main() {
  testWidgets(
    'mixed port validates, skips legacy occupied ports, removes shared button and moves controller out',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const PortsPage(),
        source: _source,
      );
      expect(find.text('共用覆写'), findsNothing);
      expect(find.text('YAML'), findsNothing);
      expect(find.text(_controller), findsNothing);
      expect(find.text('mixed-port'), findsNothing);
      expect(find.text('allow-lan'), findsNothing);
      expect(find.text('authentication'), findsNothing);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      expect(find.byType(ConfigEmphasisGroup), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(_accounts)).dx,
        closeTo(tester.getTopLeft(find.text(_lan)).dx, 0.5),
      );
      expect(find.text('自动 (7892)'), findsOneWidget);
      await _press(tester, _mixed);
      _dialog(tester, _mixed);
      for (final input in [
        '',
        '-5',
        '1023',
        '65536',
        '1e4',
        '0x1000',
        '7890',
        '7891',
      ]) {
        await _edit(tester, input);
        await _press(tester, '保存');
        _dialog(tester, _mixed);
        expect(_fields(c), isEmpty);
      }
      expect(find.textContaining('已用于 HTTP'), findsOneWidget);
      await _edit(tester, '65535');
      await _press(tester, '保存');
      expect(c.read(configOverridesProvider).global, {'mixed-port': 65535});
      expect(find.text('共用设置'), findsOneWidget);
      await _press(tester, _mixed);
      await tester.tap(find.byTooltip('清除覆写').last);
      await tester.pumpAndSettle();
      expect(find.text('自动 (7892)'), findsOneWidget);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

  testWidgets(
    'legacy independent ports stay hidden and survive opening the page',
    (tester) async {
      final initial = const ConfigOverrides.empty()
          .setField('port', 8888)
          .setField('ipv6', true, scope: configTestScope);
      final c = await mountConfigPage(
        tester,
        const PortsPage(),
        source: _source,
        edits: initial
            .setField('port', 8234, scope: configTestScope)
            .setField('socks-port', 9234, scope: configTestScope),
      );
      expect(find.text(_separate), findsNothing);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(find.text('代理端口与局域网'), findsOneWidget);
      expect(_fields(c), {'ipv6': true, 'port': 8234, 'socks-port': 9234});
      expect(c.read(configOverridesProvider).global, initial.global);
    },
  );

  testWidgets('legacy mixed port override can be restored in place', (
    tester,
  ) async {
    final inherited = const ConfigOverrides.empty().setField(
      'mixed-port',
      8888,
    );
    final c = await mountConfigPage(
      tester,
      const PortsPage(),
      edits: inherited.setField('mixed-port', 8080, scope: configTestScope),
    );
    expect(find.text(_mixed), findsOneWidget);
    expect(find.text('8080'), findsOneWidget);
    await _press(tester, _mixed);
    await tester.tap(find.byTooltip('恢复订阅默认').last);
    await tester.pumpAndSettle();
    expect(c.read(configOverridesProvider), inherited);
    expect(find.text('8888'), findsOneWidget);
  });

  test(
    'shared imports and edits allow standalone ports but reject credentials',
    () {
      const ports = {'port': 8080, 'socks-port': 1080};
      const accounts = ['alice:secretOne'];
      expect(globalAllowedKeys, isNot(contains('authentication')));
      expect(
        const ConfigOverrides.empty()
            .setField('authentication', accounts)
            .global,
        isEmpty,
      );
      expect(
        ConfigOverrides.fromJson({
          'global': {...ports, 'authentication': accounts},
        }).global,
        ports,
      );
    },
  );

  testWidgets('only masked credentials reach previews, lists and scoped YAML', (
    tester,
  ) async {
    final c = await mountConfigPage(tester, const PortsPage(), source: _source);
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
    await tester.tap(find.byTooltip('查看生效 YAML'));
    await tester.pumpAndSettle();
    _masked();
    final yaml = tester
        .widget<ConfigYamlDialog>(find.byType(ConfigYamlDialog))
        .yaml;
    expect(loadYaml(yaml), {
      'mixed-port': 7892,
      'allow-lan': true,
      'authentication': ['alice:••••••', 'bob:••••••'],
    });
    await _press(tester, '关闭');
    _masked();
    expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
  });

  testWidgets(
    'LAN accounts nest under allow-lan, stay local and validate cleanly',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const PortsPage(),
        width: 320,
        dark: true,
      );
      expect(find.text(_accounts), findsNothing);
      await _press(tester, _lan);
      expect(_on(tester, _lan), isTrue);
      expect(find.text(_accounts), findsOneWidget);
      await _press(tester, _accounts);
      _dialog(tester, _accounts);
      await _edit(tester, 'alice');
      await _edit(tester, 'newSecret:trailingSecret', 1);
      await _press(tester, '添加');
      expect(find.text('alice · ••••••'), findsOneWidget);
      _masked();
      await _press(tester, '保存');
      expect(_fields(c)['authentication'], ['alice:newSecret:trailingSecret']);
      expect(c.read(configOverridesProvider).global, {'allow-lan': true});
      _masked();
      await _press(tester, _accounts);
      await tester.tap(find.byTooltip('删除'));
      await tester.pumpAndSettle();
      await _press(tester, '保存');
      expect(_fields(c), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no current profile exposes global port and LAN only', (
    tester,
  ) async {
    final c = await mountConfigPage(
      tester,
      const PortsPage(),
      selected: false,
      width: 320,
      scale: 1.3,
    );
    expect(find.text(_accounts), findsNothing);
    expect(find.byTooltip('查看生效 YAML'), findsNothing);
    await _press(tester, _lan);
    expect(c.read(configOverridesProvider).global, {'allow-lan': true});
    expect(tester.takeException(), isNull);
  });
}
