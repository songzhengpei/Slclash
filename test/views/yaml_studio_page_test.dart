import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/mihomo_config/yaml_diff.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';
import 'package:fl_clash/views/config/yaml_studio_page.dart';
import 'package:fl_clash/views/config/yaml_studio_views.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import 'config_page_harness.dart';
import 'yaml_studio_harness.dart';

const _source = 'authentication:\n  - "alice:private:part"\nipv6: true\n';
const _patch = 'authentication: ["bob:private:patch"]';
CodeEditor _editor(WidgetTester tester) => tester.widget<CodeEditor>(find.byType(CodeEditor));
List<YamlLine> _rows(WidgetTester tester) => tester.widget<YamlDiffView>(find.byType(YamlDiffView)).lines;

void main() {
  testWidgets('large text keeps the YAML tabs and diff labels legible', (tester) async {
    await mountStudio(tester, width: 320, scale: 1.2);
    expect(find.byWidgetPredicate((w) => w is SurgeSlidingTrack), findsOneWidget);
    for (final label in ['仅看差异', '完整对比']) {
      expect(tester.getSize(find.text(label)).height, lessThan(32));
    }
    expect(find.text('自动换行'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(tester.widget<YamlDiffView>(find.byType(YamlDiffView)).wordWrap, isTrue);
    await pressStudio(tester, 'A+');
    expect(find.text('115%'), findsOneWidget);
    await pressStudio(tester, '115%');
    expect(find.text('100%'), findsOneWidget);
    await pressStudio(tester, '自动换行');
    expect(tester.widget<YamlDiffView>(find.byType(YamlDiffView)).wordWrap, isFalse);
    await pressStudio(tester, '生效配置');
    expect(_editor(tester).wordWrap, isFalse);
    await pressStudio(tester, '自动换行');
    expect(_editor(tester).wordWrap, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('provider and tunnel secrets stay bound to the source', () {
    const raw = 'proxy-providers:\n  plan:\n    type: http\n    url: https://example.org/x\n    age-secret-key: secret-age\n'
        'proxies: [{name: demo, key: secret-keydata, seed: secret-seed, tls-auth: secret-auth, tls-crypt-v2: secret-v2, '
        'tlsmirror-opts: {primary-key: secret-primary}, '
        'amnezia-wg-option: {header-protection-key: secret-header}}]';
    final masked = maskAuthenticationYaml(raw);
    expect(masked, isNot(contains(RegExp('secret-(age|auth|v2|primary|header|keydata|seed)'))));
    expect(parseMihomoSourceConfig(restoreAuthenticationYaml(masked, raw)),
        parseMihomoSourceConfig(raw));
    expect(() => restoreAuthenticationYaml(
        masked.replaceFirst('example.org', 'other.example'), raw),
        throwsFormatException);
  });

  test('proxy secrets stay masked and bound to the original endpoint', () {
    const raw =
        'proxies: [{name: n, server: relay.example, userkey: client-id, '
        'ws-opts: {headers: {Authorization: token, Host: relay.example}}}]';
    final masked = maskAuthenticationYaml(raw);
    expect(masked, isNot(contains('client-id')));
    expect(masked, isNot(contains('token')));
    expect(masked, contains('Host: relay.example'));
    final result = restoreAuthenticationYaml('$masked\nipv6: true', raw);
    expect(
      parseMihomoSourceConfig(result)['proxies'],
      parseMihomoSourceConfig(raw)['proxies'],
    );
    for (final proposed in [
      masked.replaceAll('relay.example', 'other.example'),
      "${masked.replaceFirst('[{', '[&node {')}\ncopy: *node",
      masked.replaceFirst('userkey:', 'name2:'),
    ]) {
      expect(
        () => restoreAuthenticationYaml(proposed, raw),
        throwsFormatException,
      );
    }
  });
  testWidgets('all four surfaces and clipboard hide passwords, unrelated edits preserve the exact secret', (
    tester,
  ) async {
    final docs = StudioDocuments(original: _source);
    final c = await mountStudio(
      tester,
      width: 320,
      documents: docs,
      edits: const ConfigOverrides.empty().setYamlPatch(configTestScope, _patch),
    );
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments['text'] as String);
      return null;
    });
    for (final mode in ['仅看差异', '完整对比']) {
      await pressStudio(tester, mode);
      final joined = _rows(tester).map((l) => l.text).join('\n');
      expect(joined, contains('alice:••••••'));
      expect(joined, contains('bob:••••••'));
      expect(joined, isNot(contains('private')));
      await pressStudio(tester, '复制');
    }
    await pressStudio(tester, '生效配置');
    for (final (title, user) in [('最终生效', 'bob'), ('订阅原文', 'alice')]) {
      await pressStudio(tester, title);
      final editor = _editor(tester);
      expect(editor.readOnly, isTrue);
      expect(editor.controller!.text, contains('$user:••••••'));
      expect(editor.controller!.text, isNot(contains('private')));
      await pressStudio(tester, '复制');
    }
    expect(copied, hasLength(4));
    expect(copied.join(), isNot(contains('private')));
    await pressStudio(tester, '高级覆写');
    final text = _editor(tester).controller!.text;
    expect(text, contains('bob:••••••'));
    expect(text, isNot(contains('private')));
    await saveStudio(tester, '$text\nipv6: false');
    expect(find.byType(YamlStudioPage), findsOneWidget);
    expect(_editor(tester).controller!.text, isNot(contains('private')));
    expect(docs.validated, contains('bob:private:patch'));
    final actual = c.read(configOverridesProvider).profiles[configTestScope]!.yamlPatch!;
    expect(parseMihomoSourceConfig(actual), {
      'authentication': ['bob:private:patch'],
      'ipv6': false,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty guidance, syntax feedback and immediate diff refresh without leaving editor', (
    tester,
  ) async {
    final c = await mountStudio(
      tester,
      dark: true,
      width: 320,
      edits: const ConfigOverrides.empty().setField('port', 8080, scope: configTestScope),
    );
    await pressStudio(tester, '高级覆写');
    expect(find.textContaining('自动生效'), findsOneWidget);
    expect(find.text('当前已通过界面修改 1 项'), findsOneWidget);
    expect(find.textContaining('store-fake-ip: true'), findsOneWidget);
    expect(_editor(tester).controller!.text, isEmpty);
    await saveStudio(tester, 'profile: [');
    expect(find.byType(CommonDialog), findsOneWidget);
    expect(find.textContaining('语法错误'), findsOneWidget);
    await pressStudio(tester, '继续编辑');
    const draft = 'profile:\n  store-fake-ip: true';
    await saveStudio(tester, draft);
    expect(c.read(configOverridesProvider).profiles[configTestScope]!.yamlPatch, draft);
    expect(find.byType(CodeEditor), findsOneWidget);
    await pressStudio(tester, '差异对比');
    expect(
      _rows(tester).any((l) => l.change == YamlChange.added && l.text.contains('store-fake-ip: true')),
      isTrue,
    );
    await pressStudio(tester, '生效配置');
    expect(_editor(tester).controller!.text, contains('store-fake-ip: true'));
    await pressStudio(tester, '高级覆写');
    expect(_editor(tester).controller!.text, draft);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(YamlStudioPage), findsNothing);
  });

  testWidgets('draft survives tabs and system back confirms from the diff', (tester) async {
    await mountStudio(tester);
    await pressStudio(tester, '高级覆写');
    _editor(tester).controller!.text = 'ipv6: true';
    await tester.pumpAndSettle();
    await pressStudio(tester, '差异对比');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃修改'), findsWidgets);
    await pressStudio(tester, '取消');
    await pressStudio(tester, '高级覆写');
    expect(_editor(tester).controller!.text, 'ipv6: true');
    expect(tester.takeException(), isNull);
  });

  testWidgets('search in the read-only preview does not modify the draft', (tester) async {
    await mountStudio(tester, width: 320);
    await pressStudio(tester, '生效配置');
    final label = MaterialLocalizations.of(tester.element(find.byType(CodeEditor))).searchFieldLabel;
    await pressStudio(tester, label);
    await tester.enterText(find.byType(TextField), 'ipv6');
    await tester.pumpAndSettle();
    expect(_editor(tester).readOnly, isTrue);
    await pressStudio(tester, '高级覆写');
    expect(_editor(tester).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('aliasing a protected account is rejected before composition', (tester) async {
    final docs = StudioDocuments();
    final initial = const ConfigOverrides.empty().setYamlPatch(configTestScope, _patch);
    final c = await mountStudio(tester, edits: initial, documents: docs);
    await pressStudio(tester, '高级覆写');
    await saveStudio(tester, 'authentication: &account ["bob:••••••"]\nextra: *account');
    expect(find.textContaining('不能用别名'), findsOneWidget);
    expect(docs.compositions, 1);
    expect(c.read(configOverridesProvider), initial);
  });

  test('account aliases and placeholders outside authentication cannot carry passwords', () {
    for (final proposal in [
      'extra: &list ["bob:••••••"]\nauthentication: *list',
      'authentication: [&user "bob:••••••"]\nextra: [*user]',
      'extra: &user "bob:••••••"\nauthentication: [*user]',
      'authentication: ["bob:••••••"]\nother: {copy: "bob:••••••"}',
      'authentication: ["bob:••••••"]\nother: "bob:\\u2022\\u2022\\u2022\\u2022\\u2022\\u2022"',
    ]) {
      expect(() => restoreAuthenticationYaml(proposal, _patch), throwsFormatException);
    }
    const unrelated = 'custom: &foo [1, 2]\nother: *foo';
    expect(restoreAuthenticationYaml(unrelated, _patch), unrelated);
  });

  testWidgets('English locale localizes YAML studio validation errors', (
    tester,
  ) async {
    final docs = StudioDocuments()..reject = true;
    await mountConfigPage(
      tester,
      YamlStudioPage(
        profile: const Profile(
          id: 9,
          label: '日常线路',
          autoUpdateDuration: Duration.zero,
        ),
        scope: configTestScope,
      ),
      locale: const Locale('en'),
      width: 320,
      documents: docs,
    );
    await pressStudio(tester, 'Overrides');
    _editor(tester).controller!.text = 'profile: [';
    await tester.pumpAndSettle();
    await pressStudio(tester, 'Save');
    expect(find.text('Override not saved'), findsOneWidget);
    expect(find.textContaining('Syntax error near line'), findsOneWidget);
    expect(find.textContaining('语法错误'), findsNothing);
    await pressStudio(tester, 'Continue editing');

    _editor(tester).controller!.text = 'ipv6: true';
    await tester.pumpAndSettle();
    await pressStudio(tester, 'Save');
    expect(find.textContaining('Core validation failed'), findsOneWidget);
    expect(find.textContaining('内核未通过校验'), findsNothing);
    await pressStudio(tester, 'Continue editing');
  });
}
