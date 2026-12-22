import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/config/yaml_studio_page.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/views/config/override_labels.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import 'yaml_studio_harness.dart';

const _scope = '9:owner';
const _source = '# original\nipv6: false\nrules: []\n';
const _profile = Profile(id: 9, label: '日常线路', autoUpdateDuration: Duration.zero);

void main() {
  test('reading the original preserves file bytes and never establishes ownership', () async {
    final home = await Directory.systemTemp.createTemp('yaml-document-');
    AppPath.useDirectoryForTesting(home);
    final container = ProviderContainer(overrides: [currentProfileProvider.overrideWith((_) => _profile)]);
    addTearDown(() async {
      container.dispose();
      AppPath.resetForTesting();
      await home.delete(recursive: true);
    });
    final path = File(await appPath.getProfilePath('9'));
    await path.create(recursive: true);
    await path.writeAsString(_source);
    final bytes = await path.readAsBytes();
    final docs = container.read(yamlDocumentsProvider);
    final scopeSubscription = container.listen(overrideScopeProvider, (_, _) {});
    addTearDown(scopeSubscription.close);
    expect(await docs.source(9, null), _source);
    expect(await docs.scopeFor(9), isNull);
    expect(await container.read(overrideScopeProvider.future), isNull);
    final scope = await docs.createScope(9);
    expect(await container.refresh(overrideScopeProvider.future), scope);
    expect(await docs.scopeFor(9), scope);
    await expectLater(docs.source(9, '9:old'), throwsA(isA<Exception>()));
    expect(await docs.source(9, scope), _source);
    expect(await path.readAsBytes(), bytes);
  });

  test('all shared keys have public names and sensitive previews are masked', () {
    expect(overrideLabels.keys, containsAll(globalAllowedKeys));
    expect(overridePreview('authentication', ['alice:password']), '••••••');
    expect(overridePreview('secret', 'private'), '••••••');
    expect(overridePreview('custom', 'user%40domain'), '••••••');
    expect(
      overridePreview('nested', {
        'sub': ['a@b'],
      }),
      '••••••',
    );
    expect(overridePreview('dns.nameserver', ['1.1.1.1', 'https://dns.example/dns-query']), '2 项');
  });

  testWidgets('syntax, root, synthesis and core failures keep the draft and do not persist', (tester) async {
    final docs = StudioDocuments();
    final container = await mountStudio(tester, documents: docs, width: 320);
    await pressStudio(tester, '高级覆写');
    for (final draft in ['secret: [private', '- private', 'ipv6: invalid', 'ipv6: true']) {
      docs.reject = true;
      await saveStudio(tester, draft);
      expect(find.text('覆写未保存'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(container.read(configOverridesProvider).profiles, isEmpty);
      await pressStudio(tester, '继续编辑');
      expect(tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text, draft);
    }
    expect(docs.compositions, 3);
    docs.reject = false;
    const valid = 'ipv6: true\nlog-level: debug';
    await saveStudio(tester, valid);
    expect(parseMihomoSourceConfig(docs.validated!)['ipv6'], isTrue);
    expect(container.read(configOverridesProvider).profiles[_scope]!.yamlPatch, valid);
    expect(find.byType(YamlStudioPage), findsOneWidget);
    await pressStudio(tester, '高级覆写');
    expect(tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text, valid);
    await saveStudio(tester, '  ');
    expect(container.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('source and effective YAML are separate read-only documents', (tester) async {
    final edits = const ConfigOverrides.empty().setYamlPatch(_scope, 'ipv6: true');
    final container = await mountStudio(tester, edits: edits);
    await pressStudio(tester, '生效配置');
    for (final original in [true, false]) {
      await pressStudio(tester, original ? '订阅原文' : '最终生效');
      final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
      expect(editor.readOnly, isTrue);
      if (original) {
        expect(editor.controller!.text, _source);
      } else {
        expect(parseMihomoSourceConfig(editor.controller!.text)['ipv6'], isTrue);
      }
    }
    expect(container.read(configOverridesProvider), edits);
  });

  testWidgets('discarding a changed draft requires explicit confirmation', (tester) async {
    final container = await mountStudio(tester);
    await pressStudio(tester, '高级覆写');
    tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text = 'ipv6: true';
    await tester.pumpAndSettle();
    for (final choice in ['取消', '放弃修改']) {
      final back = MaterialLocalizations.of(tester.element(find.byType(YamlStudioPage))).backButtonTooltip;
      await tester.tap(find.byTooltip(back).last);
      await tester.pumpAndSettle();
      expect(find.byType(CommonDialog), findsOneWidget);
      await pressStudio(tester, choice);
      expect(find.byType(YamlStudioPage), choice == '取消' ? findsOneWidget : findsNothing);
    }
    expect(container.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('first save creates only a profile edit and rejects a changed owner', (tester) async {
    final docs = StudioDocuments()..owner = null;
    final container = await mountStudio(tester, documents: docs);
    await pressStudio(tester, '高级覆写');
    await saveStudio(tester, 'ipv6: true');
    final first = container.read(configOverridesProvider);
    expect(first.profiles[_scope]!.yamlPatch, 'ipv6: true');
    expect(first.global, isEmpty);
    await pressStudio(tester, '高级覆写');
    docs.owner = '9:replacement';
    await saveStudio(tester, 'ipv6: false');
    expect(find.textContaining('订阅或设置已更新'), findsOneWidget);
    expect(container.read(configOverridesProvider), first);
  });
}
