import 'package:fl_clash/state.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge_feedback.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/advanced_page.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'config_page_harness.dart';
import 'yaml_studio_harness.dart';

const _original = {
  'unified-delay': false,
  'tcp-concurrent': false,
  'find-process-mode': 'strict',
  'keep-alive-interval': 0,
  'log-level': 'error',
  'geodata-loader': 'memconservative',
  'global-ua': 'SlClash',
};

const _changed = {
  'unified-delay': true,
  'tcp-concurrent': true,
  'find-process-mode': 'always',
  'keep-alive-interval': 3600,
  'log-level': 'warning',
  'geodata-loader': 'standard',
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

Future<void> _submit(WidgetTester tester, String value) async {
  await tester.enterText(find.byType(TextField), value);
  await _tap(tester, '保存');
}

Future<void> _seven(WidgetTester tester, {bool revert = false}) async {
  await _tap(tester, '统一延迟');
  await _tap(tester, 'TCP 并发连接');
  for (final (key, option) in [
    ('进程匹配模式', revert ? '严格匹配' : '始终匹配'),
    ('日志级别', revert ? '错误' : '警告'),
    ('地理数据加载器', revert ? '省内存模式' : '标准模式'),
  ]) {
    await _tap(tester, key);
    expect(find.byType(CommonDialog), findsOneWidget);
    await _tap(tester, option);
  }
  await _tap(tester, '保活间隔');
  expect(find.textContaining('填 0 关闭保活'), findsNothing);
  await _submit(tester, revert ? '0' : '3600');
  await _tap(tester, '全局用户代理（UA）');
  await _tap(tester, revert ? 'SlClash' : 'clash.meta');
  await _tap(tester, '保存');
}

void main() {
  testWidgets(
    'compact profile feedback fits between toolbar controls and above both scopes',
    (tester) async {
      await mountConfigPage(
        tester,
        const StatusManager(child: AdvancedPage()),
        width: 320,
        edits: const ConfigOverrides.empty().setField(
          'global-ua',
          'clash.meta',
          scope: configTestScope,
        ),
      );
      final context = tester.element(find.byType(AdvancedPage));
      final message = settingsNotice(
        context,
        const SettingsApplyStatus(
          SettingsApplyPhase.deferred,
          scope: SettingsEditScope.allProfiles,
        ),
        '已保存为全局覆写（所有订阅），启动后生效',
      );
      expect(message, '所有订阅已保存，启动后生效');
      context.showNotifier(
        message,
        tag: 'settings-apply',
        compact: true,
        duration: const Duration(milliseconds: 1800),
      );
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(SurgeFeedback));
      expect(rect.center.dx, closeTo(160, 1));
      expect(find.text('开启订阅覆写'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(SurgeFeedback), findsNothing);
    },
  );

  for (final all in [false, true]) {
    testWidgets('all seven options save in their own scope, all=$all', (
      tester,
    ) async {
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        source: _original,
        height: 1120,
      );
      await _tap(tester, all ? '共用覆写' : '开启订阅覆写');
      for (final key in _original.keys) {
        expect(find.text(key), findsOneWidget);
      }
      await _seven(tester);
      final saved = c.read(configOverridesProvider);
      if (all) {
        expect(saved.global, _changed);
        expect(saved.profiles, isEmpty);
        globalState.navigatorKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.text('共用设置'), findsNWidgets(7));
        await _tap(tester, '保活间隔');
        expect(find.byType(TextField), findsNothing);
        expect(c.read(configOverridesProvider), saved);
      } else {
        const general = {'unified-delay', 'tcp-concurrent', 'log-level'};
        expect(saved.global, {for (final key in general) key: _changed[key]});
        expect(saved.profiles[configTestScope]!.fields, {
          for (final key in _changed.keys)
            if (!general.contains(key)) key: _changed[key],
        });
        expect(find.text('已修改'), findsNWidgets(4));
        await _seven(tester, revert: true);
        expect(c.read(configOverridesProvider).profiles, isEmpty);
      }
      expect(find.text('已修改'), findsNothing);
      expect(find.text('清空覆写'), findsNothing);
    });
  }

  testWidgets(
    'clear only the active structured core options and separately clear YAML',
    (tester) async {
      final base = const ConfigOverrides.empty()
          .setField('mixed-port', 8100)
          .setField('dns.enable', true, scope: configTestScope)
          .setField('ipv6', true, scope: configTestScope)
          .setField('port', 8200, scope: configTestScope);
      final patch = base.setYamlPatch(configTestScope, 'mode: rule');
      final shared = patch.setField('log-level', 'warning');
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        height: 1080,
        edits: shared.setField('log-level', 'debug', scope: configTestScope),
      );
      await _tap(tester, '开启订阅覆写');
      expect(find.textContaining('1 项修改'), findsOneWidget);
      await _tap(tester, '关闭覆写');
      expect(c.read(configOverridesProvider), shared);
      await _tap(tester, '日志级别');
      await _tap(tester, '清除覆写');
      expect(c.read(configOverridesProvider), patch);
      expect(find.text('已覆写'), findsOneWidget);
      await tester.longPress(find.text('配置 YAML（对比 · 编辑）'));
      await tester.pumpAndSettle();
      await _tap(tester, '清除覆写 YAML');
      expect(c.read(configOverridesProvider), base);
    },
  );

  testWidgets(
    'invalid intervals and unsafe UA stay in the dialog; custom UA remains private',
    (tester) async {
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        width: 320,
        selected: false,
      );
      expect(find.text('开启订阅覆写'), findsNothing);
      await _tap(tester, '共用覆写');
      expect(find.text('配置 YAML（对比 · 编辑）'), findsNothing);
      await _tap(tester, '保活间隔');
      await _submit(tester, '3601');
      expect(find.textContaining('请输入 0–3600'), findsOneWidget);
      await _submit(tester, ' 31 ');
      await _tap(tester, '全局用户代理（UA）');
      for (final text in ['', 'agent\nother', 'user:pass', 'Token=private']) {
        await _submit(tester, text);
        expect(find.textContaining('不含账号'), findsOneWidget);
      }
      await _submit(tester, 'private-agent/1.2');
      expect(find.text('自定义'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(c.read(configOverridesProvider).global, {
        'keep-alive-interval': 31,
        'global-ua': 'private-agent/1.2',
      });
      await _tap(tester, '保活间隔');
      await _tap(tester, '清除覆写');
      expect(c.read(configOverridesProvider).global.keys, ['global-ua']);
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
        expect(find.text('通用设置'), findsOneWidget);
        expect(find.text('本机设置'), findsNothing);
        for (final title in ['查看最终生效 YAML', '查看订阅原文', '覆写 YAML（高级）']) {
          expect(find.text(title), findsNothing);
        }
        expect(find.text('https://resolver.example.org'), findsOneWidget);
        expect(find.textContaining('private'), findsNothing);
        await _tap(tester, '测速链接');
        for (final bad in [
          'ftp://example.org',
          'https://',
          'http://bad host',
          'https://test:65536',
        ]) {
          await _submit(tester, bad);
          expect(find.textContaining('有效的 HTTP'), findsOneWidget);
          expect(c.read(appSettingProvider).testUrl, value);
        }
        await _submit(tester, '  http://example.com/secret  ');
        expect(c.read(appSettingProvider).testUrl, 'http://example.com/secret');
        expect(find.text('http://example.com'), findsOneWidget);
        await _tap(tester, '测速链接');
        await _tap(tester, '恢复默认');
        expect(c.read(appSettingProvider).testUrl, defaultTestUrl);
        expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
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
      for (final title in ['查看订阅原文', '查看最终生效 YAML', '覆写 YAML（高级）']) {
        expect(find.text(title), findsNothing);
      }
      await _tap(tester, '配置 YAML（对比 · 编辑）');
      expect(find.text('差异对比'), findsOneWidget);
      expect(find.text('仅看差异'), findsOneWidget);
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
