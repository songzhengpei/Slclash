import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/advanced_page.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'config_page_harness.dart';
import 'yaml_studio_harness.dart';

const _original = {
  'unified-delay': false,
  'tcp-concurrent': false,
  'find-process-mode': 'strict',
  'log-level': 'error',
  'global-ua': 'SlClash',
};

const _changed = {
  'unified-delay': true,
  'tcp-concurrent': true,
  'find-process-mode': 'always',
  'log-level': 'warning',
  'global-ua': 'clash.meta',
};

Future<void> _tap(WidgetTester tester, String title) async {
  final target = find.text(title).last;
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(find.byType(SnackBar), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
  expect(tester.takeException(), isNull);
}

Future<void> _toggleEdit(WidgetTester tester) async {
  await tester.tap(find.byTooltip('编辑此订阅配置'));
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester, String value) async {
  await tester.enterText(find.byType(TextField), value);
  await _tap(tester, '保存');
}

Future<void> _five(WidgetTester tester, {bool revert = false}) async {
  await _tap(tester, '统一延迟');
  await _tap(tester, 'TCP 并发连接');
  for (final (key, option) in [
    ('进程匹配模式', revert ? '严格匹配' : '始终匹配'),
    ('日志级别', revert ? '错误' : '警告'),
  ]) {
    await _tap(tester, key);
    expect(find.byType(CommonDialog), findsOneWidget);
    await _tap(tester, option);
  }
  await _tap(tester, '全局用户代理（UA）');
  await _tap(tester, revert ? 'SlClash' : 'clash.meta');
  await _tap(tester, '保存');
}

void main() {
  testWidgets(
    'Android removes dead keep-alive-interval and geodata-loader, hosts loopback controller, and scopes core options to profile',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        source: _original,
        height: 1120,
      );
      expect(find.text('共用覆写'), findsNothing);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(find.text('保活间隔'), findsNothing);
      expect(find.text('地理数据加载器'), findsNothing);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      expect(find.text('订阅内核配置'), findsOneWidget);
      expect(find.text('本地控制端口'), findsOneWidget);
      for (final rawKey in [
        'unified-delay',
        'tcp-concurrent',
        'find-process-mode',
        'log-level',
        'global-ua',
        'external-controller',
      ]) {
        expect(find.text(rawKey), findsNothing, reason: rawKey);
      }

      // Edit all 5 profile core options strictly in profile scope.
      await _toggleEdit(tester);
      await _five(tester);
      final saved = c.read(configOverridesProvider);
      expect(saved.global, isEmpty);
      expect(saved.profiles[configTestScope]!.fields, _changed);
      expect(find.text('已修改'), findsNWidgets(5));

      await _five(tester, revert: true);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

  testWidgets(
    'controller moved into AdvancedPage enforces loopback-only global setting',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        source: const {'external-controller': '0.0.0.0:8080'},
      );
      bool on() => tester
          .widget<ConfigSwitchTile>(
            find.widgetWithText(ConfigSwitchTile, '本地控制端口'),
          )
          .value;
      expect(on(), isFalse);
      await _tap(tester, '本地控制端口');
      expect(
        c.read(configOverridesProvider).global['external-controller'],
        '127.0.0.1:9090',
      );
      expect(on(), isTrue);
      await _tap(tester, '本地控制端口');
      expect(c.read(configOverridesProvider).global['external-controller'], '');
    },
  );

  testWidgets(
    'clear only active profile core options and separately clear YAML',
    (tester) async {
      final base = const ConfigOverrides.empty()
          .setField('mixed-port', 8100)
          .setField('dns.enable', true, scope: configTestScope)
          .setField('ipv6', true, scope: configTestScope);
      final patch = base.setYamlPatch(configTestScope, 'mode: rule');
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        height: 1080,
        edits: patch.setField('log-level', 'debug', scope: configTestScope),
      );
      await _toggleEdit(tester);
      expect(find.textContaining('1 项修改'), findsOneWidget);
      await _tap(tester, '恢复默认');
      expect(c.read(configOverridesProvider), patch);
      expect(find.text('已覆写'), findsOneWidget);
      await tester.tap(find.byTooltip('恢复订阅默认'));
      await tester.pumpAndSettle();
      await _tap(tester, '清除覆写 YAML');
      expect(c.read(configOverridesProvider), base);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      '320dp device URL hides user info, path, query and fragment, dark=$dark',
      (tester) async {
        const value =
            'https://private:private@resolver.example.org:8443/private?key=private#private';
        final c = await mountConfigPage(
          tester,
          const AdvancedPage(),
          width: 320,
          dark: dark,
          appSettings: const AppSettingProps(testUrl: value),
        );
        expect(find.text('测速链接'), findsOneWidget);
        expect(find.text('https://resolver.example.org'), findsOneWidget);
        expect(find.textContaining('private'), findsNothing);
        await _tap(tester, '测速链接');
        await _submit(tester, '  http://example.com/secret  ');
        expect(c.read(appSettingProvider).testUrl, 'http://example.com/secret');
        expect(find.text('http://example.com'), findsOneWidget);
        await _tap(tester, '测速链接');
        await _tap(tester, '恢复默认');
        expect(c.read(appSettingProvider).testUrl, defaultTestUrl);
      },
    );
  }

  testWidgets(
    'one YAML entry opens the comparison inside the current profile',
    (tester) async {
      await mountConfigPage(
        tester,
        const AdvancedPage(),
        height: 1000,
        documents: StudioDocuments(),
      );
      expect(find.text('查看 / 编辑'), findsOneWidget);
      await _tap(tester, '配置 YAML（对比 · 编辑）');
      expect(find.text('差异对比'), findsOneWidget);
    },
  );

  test('masked passwords cannot move to another field', () {
    const before = 'authentication: ["bob:hidden"]';
    expect(
      () => restoreAuthenticationYaml('global-ua: "bob:••••••"', before),
      throwsFormatException,
    );
    expect(
      () => restoreAuthenticationYaml('authentication: ["eve:••••••"]', before),
      throwsFormatException,
    );
    expect(
      () => maskAuthenticationYaml('authentication: [123]'),
      throwsFormatException,
    );
  });
}
