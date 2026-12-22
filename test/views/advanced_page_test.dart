import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/views/config/advanced_page.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import 'config_page_harness.dart';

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

class _Documents implements YamlDocuments {
  String? validated;
  @override
  Future<String?> scopeFor(int id) async => configTestScope;
  @override
  Future<String> createScope(int id) async => configTestScope;
  @override
  Future<String> source(int id, String? scope) async =>
      '# source\nauthentication:\n  - "alice:private:part"\nipv6: true\n';

  @override
  Future<EffectiveConfig> compose(int id, ConfigOverrides overrides) async => synthesizeEffectiveConfig(
    source: parseMihomoSourceConfig(await source(id, configTestScope)),
    overrides: overrides,
    scopeKey: configTestScope,
  );
  @override
  Future<bool> validate(String yaml) async {
    validated = yaml;
    return true;
  }
}

Future<void> _tap(WidgetTester tester, String title) async {
  final target = find.text(title).last;
  if (target.hitTestable().evaluate().isEmpty) await tester.ensureVisible(target);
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
  await _submit(tester, revert ? '0' : '3600');
  await _tap(tester, '全局用户代理（UA）');
  await _tap(tester, revert ? 'SlClash' : 'clash.meta');
  await _tap(tester, '保存');
}

void main() {
  for (final all in [false, true]) {
    testWidgets('all seven options save in their own scope, all=$all', (tester) async {
      final c = await mountConfigPage(tester, const AdvancedPage(), source: _original, height: 1120);
      if (all) await _tap(tester, '所有订阅');
      for (final key in _original.keys) {
        expect(find.text(key), findsOneWidget);
      }
      await _seven(tester);
      final saved = c.read(configOverridesProvider);
      if (all) {
        expect(saved.global, _changed);
        expect(saved.profiles, isEmpty);
        await _tap(tester, '当前订阅 · 日常线路');
        expect(find.text('共用设置'), findsNWidgets(7));
        await _seven(tester, revert: true);
        expect(c.read(configOverridesProvider).profiles[configTestScope]!.fields, _original);
        await _seven(tester);
        expect(c.read(configOverridesProvider), saved);
      } else {
        expect(saved.global, isEmpty);
        expect(saved.profiles[configTestScope]!.fields, _changed);
        expect(find.text('已修改'), findsNWidgets(7));
        await _seven(tester, revert: true);
        expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
      }
      expect(find.text('已修改'), findsNothing);
      expect(find.text('清空覆写'), findsNothing);
    });
  }

  testWidgets('clear only the active structured core options and separately clear YAML', (tester) async {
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
    for (final all in [false, true]) {
      if (all) await _tap(tester, '所有订阅');
      await _tap(tester, '清空覆写');
      expect(find.textContaining('保留覆写 YAML'), findsOneWidget);
      await _tap(tester, '清空覆写');
      expect(c.read(configOverridesProvider), all ? patch : shared);
    }
    await _tap(tester, '当前订阅 · 日常线路');
    await tester.longPress(find.text('覆写 YAML（高级）'));
    await tester.pumpAndSettle();
    await _tap(tester, '清除覆写 YAML');
    expect(c.read(configOverridesProvider), base);
  });

  testWidgets('invalid intervals and unsafe UA stay in the dialog; custom UA remains private', (
    tester,
  ) async {
    final c = await mountConfigPage(tester, const AdvancedPage(), width: 320, selected: false);
    expect(find.textContaining('当前未选择订阅'), findsOneWidget);
    expect(find.text('查看最终生效 YAML'), findsNothing);
    await _tap(tester, '保活间隔');
    await _submit(tester, '3601');
    expect(find.textContaining('请输入 0–3600'), findsOneWidget);
    await _submit(tester, '30');
    await _tap(tester, '全局用户代理（UA）');
    for (final text in ['', 'agent\nother', 'user:pass', 'Token=private']) {
      await _submit(tester, text);
      expect(find.textContaining('不含账号'), findsOneWidget);
    }
    await _submit(tester, 'private-agent/1.2');
    expect(find.text('自定义'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    expect(c.read(configOverridesProvider).global, {
      'keep-alive-interval': 30,
      'global-ua': 'private-agent/1.2',
    });
    await _tap(tester, '保活间隔');
    await _tap(tester, '清除覆写');
    expect(c.read(configOverridesProvider).global.keys, ['global-ua']);
  });

  for (final dark in [false, true]) {
    testWidgets('320dp device URL hides user info, path, query and fragment, dark=$dark', (tester) async {
      const value = 'https://private:private@resolver.example.org:8443/private?key=private#private';
      final c = await mountConfigPage(
        tester,
        const AdvancedPage(),
        width: 320,
        dark: dark,
        appSettings: const AppSettingProps(testUrl: value),
      );
      expect(find.text('测速链接'), findsNothing);
      await _tap(tester, '所有订阅');
      for (final title in ['查看最终生效 YAML', '查看订阅原文', '覆写 YAML（高级）']) {
        expect(find.text(title), findsNothing);
      }
      expect(find.text('https://resolver.example.org'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      await _tap(tester, '测速链接');
      for (final bad in ['ftp://example.org', 'https://', 'http://bad host', 'https://test:65536']) {
        await _submit(tester, bad);
        expect(find.textContaining('有效的 HTTP'), findsOneWidget);
        expect(c.read(appSettingProvider).testUrl, value);
      }
      await _submit(tester, 'http://example.com/secret');
      expect(c.read(appSettingProvider).testUrl, 'http://example.com/secret');
      expect(find.text('http://example.com'), findsOneWidget);
      await _tap(tester, '测速链接');
      await _tap(tester, '恢复默认');
      expect(c.read(appSettingProvider).testUrl, defaultTestUrl);
      expect(c.read(configOverridesProvider), const ConfigOverrides.empty());
    });
  }

  testWidgets('source, effective and editable YAML mask passwords and preserve unrelated edits', (
    tester,
  ) async {
    final documents = _Documents();
    const patch = 'authentication: ["bob:private:patch"]\n';
    final c = await mountConfigPage(
      tester,
      const AdvancedPage(),
      documents: documents,
      height: 1060,
      edits: const ConfigOverrides.empty().setYamlPatch(configTestScope, patch),
    );
    for (final (name, user) in [('查看订阅原文', 'alice'), ('查看最终生效 YAML', 'bob'), ('覆写 YAML（高级）', 'bob')]) {
      await _tap(tester, name);
      final page = tester.widget<EditorPage>(find.byType(EditorPage));
      final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
      expect(page.content, isNot(contains('private')));
      expect(editor.controller!.text, contains('$user:••••••'));
      if (name == '覆写 YAML（高级）') {
        expect(editor.readOnly, isFalse);
        editor.controller!.text += '\nipv6: false';
        await tester.pumpAndSettle();
        await _tap(tester, '保存');
      } else {
        expect(editor.readOnly, isTrue);
        Navigator.pop(tester.element(find.byType(EditorPage)));
        await tester.pumpAndSettle();
      }
    }
    expect(documents.validated, contains('bob:private:patch'));
    final saved = parseMihomoSourceConfig(
      c.read(configOverridesProvider).profiles[configTestScope]!.yamlPatch!,
    );
    expect(saved, {
      'authentication': ['bob:private:patch'],
      'ipv6': false,
    });
  });

  test('masked passwords cannot move to another field', () {
    const before = 'authentication: ["bob:hidden"]';
    expect(() => restoreAuthenticationYaml('global-ua: "bob:••••••"', before), throwsFormatException);
    expect(() => restoreAuthenticationYaml('authentication: ["eve:••••••"]', before), throwsFormatException);
    expect(() => maskAuthenticationYaml('authentication: [123]'), throwsFormatException);
  });
}
