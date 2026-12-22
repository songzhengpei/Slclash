import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/my_overrides_page.dart';
import 'package:fl_clash/views/config/override_labels.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

const _scope = '9:owner';
const _source = '# original\nipv6: false\nrules: []\n';
const _edit = '编辑覆写 YAML（高级）';

class _Documents implements YamlDocuments {
  String? owner = _scope;
  String? validated;
  bool reject = false;
  int compositions = 0;

  @override
  Future<String?> scopeFor(int id) async => owner;

  @override
  Future<String> createScope(int id) async => owner = _scope;

  @override
  Future<String> source(int id, String? scope) async => _source;

  @override
  Future<EffectiveConfig> compose(int id, ConfigOverrides overrides) async {
    compositions++;
    return synthesizeEffectiveConfig(
      source: parseMihomoSourceConfig(_source),
      overrides: overrides,
      scopeKey: owner,
    );
  }

  @override
  Future<bool> validate(String yaml) async {
    validated = yaml;
    if (reject) throw const FormatException('token=private');
    return true;
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  bool selected = true,
  bool dark = false,
  double width = 384,
  ConfigOverrides edits = const ConfigOverrides.empty(),
  _Documents? documents,
}) async {
  final size = Size(width, 824);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final docs = documents ?? _Documents();
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      currentProfileProvider.overrideWith(
        (_) => selected ? const Profile(id: 9, label: '日常线路', autoUpdateDuration: Duration.zero) : null,
      ),
      configOverridesProvider.overrideWithBuild((_, _) => edits),
      yamlDocumentsProvider.overrideWithValue(docs),
      overrideScopeProvider.overrideWith((ref) {
        ref.watch(configOverridesProvider.select((o) => o.profiles.length));
        return docs.scopeFor(9);
      }),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = dark ? StaticThemeSpec.grayBlackDark : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState.navigatorKey.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => const MyOverridesPage()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _press(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  if (target.hitTestable().evaluate().isEmpty) await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(find.byType(SnackBar), findsNothing);
}

Future<void> _save(WidgetTester tester, String draft) async {
  tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text = draft;
  await tester.pumpAndSettle();
  await _press(tester, '保存');
}

void main() {
  test('reading the original preserves file bytes and never establishes ownership', () async {
    final home = await Directory.systemTemp.createTemp('yaml-document-');
    AppPath.useDirectoryForTesting(home);
    final container = ProviderContainer();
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
    expect(await docs.source(9, null), _source);
    expect(await docs.scopeFor(9), isNull);
    final scope = await docs.createScope(9);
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

  testWidgets('current reset, scoped clear and cancel keep other scopes at 320 dp', (tester) async {
    final edits = const ConfigOverrides.empty()
        .setField('ipv6', true)
        .setField('mode', 'rule', scope: '8:other')
        .setField('ipv6', false, scope: _scope)
        .setField('authentication', ['a:private'], scope: _scope)
        .setField('secret', 'private', scope: _scope)
        .setField('x-field', 'a@b', scope: _scope)
        .setYamlPatch(_scope, 'mode: global');
    final c = await _mount(tester, width: 320, dark: true, edits: edits);
    expect(find.text('当前订阅 · 日常线路'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
    expect(find.text('••••••'), findsNWidgets(3));
    expect(find.textContaining('private'), findsNothing);
    expect(find.textContaining('a@b'), findsNothing);
    expect(find.text('已修改'), findsOneWidget);
    expect(find.text('ipv6'), findsOneWidget);
    await tester.tap(find.text('恢复').first);
    await tester.pumpAndSettle();
    final restored = edits.clearField('ipv6', scope: _scope);
    expect(c.read(configOverridesProvider), restored);
    await _press(tester, '清空覆写');
    expect(find.byType(CommonDialog), findsOneWidget);
    await _press(tester, '取消');
    expect(c.read(configOverridesProvider), restored);
    await _press(tester, '清空覆写');
    await _press(tester, '清空覆写');
    expect(c.read(configOverridesProvider), edits.clearScope(_scope));
    expect(find.text('当前订阅暂无修改，完全跟随原配置。'), findsOneWidget);
    await _press(tester, '所有订阅');
    expect(find.text(_edit), findsNothing);
    expect(find.text('开启'), findsOneWidget);
    await _press(tester, '恢复');
    expect(c.read(configOverridesProvider), edits.clearScope(_scope).clearScope());
    expect(find.text('清空覆写'), findsNothing);
    await _press(tester, '当前订阅 · 日常线路');
    expect(find.text(_edit), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shared settings remain accessible without a subscription', (tester) async {
    final edits = const ConfigOverrides.empty()
        .setField('ipv6', true)
        .setField('mode', 'rule', scope: _scope);
    final c = await _mount(tester, selected: false, edits: edits);
    expect(find.text('请先选择订阅，再查看当前订阅的修改与 YAML。'), findsOneWidget);
    expect(find.text('清空覆写'), findsNothing);
    await _press(tester, '所有订阅');
    await _press(tester, '清空覆写');
    await _press(tester, '清空覆写');
    expect(c.read(configOverridesProvider), edits.clearScope());
    expect(find.text('暂无所有订阅共用的覆写设置。'), findsOneWidget);
  });

  testWidgets('syntax, root, synthesis and core failures keep the draft and do not persist', (tester) async {
    final docs = _Documents();
    final c = await _mount(tester, documents: docs, width: 320);
    await _press(tester, _edit);
    for (final draft in ['secret: [private', '- private', 'ipv6: invalid', 'ipv6: true']) {
      docs.reject = true;
      await _save(tester, draft);
      expect(find.text('覆写未保存'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
      await _press(tester, '继续编辑');
      expect(tester.widget<CodeEditor>(find.byType(CodeEditor)).controller!.text, draft);
    }
    expect(docs.compositions, 2);
    docs.reject = false;
    const valid = 'ipv6: true\nlog-level: debug';
    await _save(tester, valid);
    expect(parseMihomoSourceConfig(docs.validated!)['ipv6'], isTrue);
    expect(c.read(configOverridesProvider).profiles[_scope]!.yamlPatch, valid);
    expect(find.byType(EditorPage), findsNothing);
    expect(find.text('已修改'), findsOneWidget);
    await _press(tester, _edit);
    await _save(tester, '  ');
    expect(c.read(configOverridesProvider).profiles, isEmpty);
    expect(find.text('清空覆写'), findsNothing);
  });

  testWidgets('source and effective YAML are separate read-only documents', (tester) async {
    final edits = const ConfigOverrides.empty().setYamlPatch(_scope, 'ipv6: true');
    final c = await _mount(tester, edits: edits);
    for (final original in [true, false]) {
      await _press(tester, original ? '查看订阅原文' : '查看最终生效 YAML');
      final editor = tester.widget<EditorPage>(find.byType(EditorPage));
      expect(editor.onSave, isNull);
      expect(tester.widget<CodeEditor>(find.byType(CodeEditor)).readOnly, isTrue);
      if (original) {
        expect(editor.content, _source);
      } else {
        expect(parseMihomoSourceConfig(editor.content!)['ipv6'], isTrue);
      }
      final back = MaterialLocalizations.of(tester.element(find.byType(EditorPage))).backButtonTooltip;
      await tester.tap(find.byTooltip(back).last);
      await tester.pumpAndSettle();
    }
    expect(c.read(configOverridesProvider), edits);
    await tester.longPress(find.text(_edit));
    await tester.pumpAndSettle();
    await _press(tester, '清除覆写 YAML');
    expect(c.read(configOverridesProvider).profiles, isEmpty);
  });

  testWidgets('first save creates only a profile edit and rejects a changed owner', (tester) async {
    final docs = _Documents()..owner = null;
    final c = await _mount(tester, documents: docs);
    await _press(tester, _edit);
    await _save(tester, 'ipv6: true');
    final first = c.read(configOverridesProvider);
    expect(first.profiles[_scope]!.yamlPatch, 'ipv6: true');
    expect(first.global, isEmpty);
    await _press(tester, _edit);
    docs.owner = '9:replacement';
    await _save(tester, 'ipv6: false');
    expect(find.textContaining('订阅或设置已更新'), findsOneWidget);
    expect(c.read(configOverridesProvider), first);
  });
}
