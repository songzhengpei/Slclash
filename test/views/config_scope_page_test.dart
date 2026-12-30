import 'dart:async';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/views/config/config_dialogs.dart';
import 'package:fl_clash/views/config/config_field_tile.dart';
import 'package:fl_clash/views/config/config_override_actions.dart';
import 'package:fl_clash/views/config/config_scope_page.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'config_page_harness.dart';

class _FirstEdit extends Fake implements YamlDocuments {
  String? owner;
  @override
  Future<String> createScope(int id) async => owner = '$id:first-owner';
}

const _keys = {'dns.ipv6', 'dns.fallback-filter.geoip-code'};
Widget _page() => ConfigScopePage(
  title: 'DNS',
  keys: _keys,
  yaml: (config, _) => config.yaml,
  builder: (context, data) => [
    data.profileSection(
      context,
      title: '订阅测试配置',
      rows: [
        ConfigSwitchTile(
          title: '测试字段',
          readOnly: data.readOnly,
          onReadOnlyTap: data.onReadOnlyTap,
          value: data.display(data.config.field<bool>(['dns', 'ipv6'])),
          source: data.config.field<bool>(['dns', 'ipv6']).source,
          onReset: data.reset('dns.ipv6'),
          resetLabel: data.resetLabel,
          onChanged: (v) => data.save({'dns.ipv6': v}),
        ),
      ],
    ),
  ],
);

Future<void> _tap(WidgetTester t, String text) async {
  await t.tap(find.text(text).last);
  await t.pumpAndSettle();
}

Future<void> _toggleEdit(WidgetTester t) async {
  await t.tap(find.byTooltip('编辑此订阅配置'));
  await t.pumpAndSettle();
}

void main() {
  final edits = const ConfigOverrides.empty()
      .setField('dns.ipv6', true)
      .setField('dns.ipv6', false, scope: configTestScope)
      .setField('mode', 'direct', scope: configTestScope)
      .setField('dns.ipv6', false, scope: '8:other')
      .setYamlPatch(
        configTestScope,
        'dns:\n  ipv6: true\n  fallback-filter:\n    geoip-code: NZ\n    geoip: true\nprofile: {store-fake-ip: true}\n',
      );
  test(
    'reset preflights all parents, rejects malformed YAML and whole sections',
    () {
      for (final yaml in [
        'dns: [',
        'dns: false',
        'dns: {fallback-filter: false}',
      ]) {
        final before = edits.setYamlPatch(configTestScope, yaml);
        expect(
          () => PageOverrideReset(before, configTestScope, _keys).build(),
          throwsFormatException,
        );
        expect(before.profiles[configTestScope]!.yamlPatch, yaml);
        expect(before.profiles[configTestScope]!.fields['dns.ipv6'], false);
      }
      expect(
        () => PageOverrideReset(edits, configTestScope, {'dns'}).build(),
        throwsFormatException,
      );
      expect(
        () => PageOverrideReset(edits, configTestScope, {'sniffer'}).build(),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'no shared button, custom YAML icon has 44dp target, scope label sits in profile header',
    (t) async {
      await mountConfigPage(t, _page());
      expect(find.text('共用覆写'), findsNothing);
      expect(find.text('YAML'), findsNothing);
      expect(find.text('开启订阅覆写'), findsNothing);
      expect(find.text('仅当前订阅 · 日常线路'), findsOneWidget);
      final yamlBtn = find.byTooltip('查看生效 YAML');
      expect(yamlBtn, findsOneWidget);
      expect(t.getSize(yamlBtn).shortestSide, greaterThanOrEqualTo(44));
      await t.tap(yamlBtn);
      await t.pumpAndSettle();
      expect(find.byType(ConfigYamlDialog), findsOneWidget);
      await _tap(t, '关闭');
    },
  );

  testWidgets(
    'unlock only changes UI, read-only tap shows toast, and explicit reset restores default',
    (t) async {
      final c = await mountConfigPage(t, _page());
      var changes = 0;
      c.listen(configOverridesProvider, (_, _) => changes++);
      await _tap(t, '测试字段');
      expect(changes, 0);
      expect(find.byType(CommonDialog), findsNothing);
      await t.pump(const Duration(seconds: 3));
      await _toggleEdit(t);
      expect(changes, 0);
      await _tap(t, '测试字段');
      expect(changes, 1);
      await t.tap(find.byTooltip('恢复订阅默认'));
      await t.pumpAndSettle();
      expect(changes, 2);
      expect(c.read(configOverridesProvider).profiles, isEmpty);
      await _toggleEdit(t);
      expect(changes, 2);
      expect(find.text('恢复默认'), findsNothing);
    },
  );
  testWidgets(
    'close previews keys without values, cancellation is inert, both layers commit once',
    (t) async {
      final c = await mountConfigPage(t, _page(), edits: edits);
      var changes = 0;
      c.listen(configOverridesProvider, (_, _) => changes++);
      await _toggleEdit(t);
      expect(find.textContaining('2 项修改'), findsOneWidget);
      expect(find.textContaining('dns.ipv6'), findsOneWidget);
      expect(find.textContaining('NZ'), findsNothing);
      await _tap(t, '取消');
      expect(changes, 0);
      await _toggleEdit(t);
      await _tap(t, '恢复默认');
      expect(changes, 1);
      final next = c.read(configOverridesProvider);
      expect(next.global, edits.global);
      expect(next.profiles['8:other'], same(edits.profiles['8:other']));
      expect(next.profiles[configTestScope]!.fields, {'mode': 'direct'});
      expect(next.profiles[configTestScope]!.patchMap, {
        'dns': {
          'fallback-filter': {'geoip': true},
        },
        'profile': {'store-fake-ip': true},
      });
      expect(
        t
            .widget<ConfigSwitchTile>(
              find.widgetWithText(ConfigSwitchTile, '测试字段'),
            )
            .readOnly,
        true,
      );
    },
  );
  testWidgets('a stale confirmation cannot override a newer configuration', (
    t,
  ) async {
    final c = await mountConfigPage(t, _page(), edits: edits);
    await _toggleEdit(t);
    final newer = edits.setField('ipv6', true);
    c.read(configOverridesProvider.notifier).value = newer;
    await t.pumpAndSettle();
    await _tap(t, '恢复默认');
    expect(c.read(configOverridesProvider), same(newer));
    await t.pump(const Duration(seconds: 3));
  });
  testWidgets('option list uses one surface and scrolls to selection', (
    t,
  ) async {
    var choice = -1;
    await mountConfigPage(
      t,
      ConfigOptionDialog<int>(
        title: '选择',
        selected: 28,
        options: [for (var i = 0; i < 30; i++) ('项目 $i', '', i)],
        onSelect: (i) => choice = i,
        onReset: () {},
      ),
      width: 320,
      scale: 1.4,
      dark: true,
    );
    expect(find.byType(CommonDialog), findsOneWidget);
    expect(find.byType(SurgeCard), findsNothing);
    expect(find.byType(SurgeListSurface), findsNothing);
    expect(find.byTooltip('恢复订阅默认'), findsOneWidget);
    expect(find.text('恢复订阅默认'), findsNothing);
    expect(find.text('项目 28').hitTestable(), findsOneWidget);
    await _tap(t, '项目 28');
    expect(choice, 28);
  });
  testWidgets('list input uses an inline hint and saves a pending draft', (
    t,
  ) async {
    List<String>? saved;
    await mountConfigPage(
      t,
      ConfigListDialog(
        title: '例外',
        addLabel: '添加域名',
        values: const [],
        onSave: (values) => saved = values,
        validate: (_) => null,
      ),
      width: 320,
    );
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, '添加域名');
    expect(find.byTooltip('添加'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'abc.example');
    await _tap(t, '保存');
    expect(saved, ['abc.example']);
  });

  testWidgets(
    'recheck committed owner even if the preview still has the old scope',
    (t) async {
      var current = configTestScope;
      final c = await mountConfigPage(
        t,
        ProviderScope(
          overrides: [overrideScopeProvider.overrideWith((_) async => current)],
          child: _page(),
        ),
        edits: edits,
      );
      await _toggleEdit(t);
      current = '9:replacement';
      await _tap(t, '恢复默认');
      expect(c.read(configOverridesProvider), same(edits));
      await t.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('map add action shares the heading row and saves the draft', (
    t,
  ) async {
    Map<String, dynamic>? saved;
    await mountConfigPage(
      t,
      ConfigMapDialog(
        title: '映射',
        values: const {},
        onSave: (values) => saved = values,
        keyLabel: '域名',
        valueLabel: '地址',
        validate: (_) => null,
      ),
      width: 320,
      dark: true,
    );
    final add = find.byTooltip('添加规则');
    expect(t.getCenter(add).dy, closeTo(t.getCenter(find.text('映射')).dy, .5));
    await t.tap(add);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'example.com');
    await t.enterText(find.byType(TextFormField).last, '1.1.1.1');
    await _tap(t, '确定');
    await _tap(t, '保存');
    expect(saved, {'example.com': '1.1.1.1'});
  });

  testWidgets(
    'unlock creates no owner, first edit acquires one and rebuilds the local scope',
    (t) async {
      final docs = _FirstEdit();
      final c = await mountConfigPage(
        t,
        ProviderScope(
          overrides: [
            yamlDocumentsProvider.overrideWithValue(docs),
            overrideScopeProvider.overrideWith((_) async => docs.owner),
            effectiveConfigProvider.overrideWith(
              (ref) async => synthesizeEffectiveConfig(
                source: const {},
                scopeKey: docs.owner,
                overrides: ref.watch(configOverridesProvider),
              ),
            ),
            sharedEffectiveConfigProvider.overrideWith(
              (ref) async => synthesizeEffectiveConfig(
                source: const {},
                scopeKey: docs.owner,
                overrides: const ConfigOverrides.empty(),
              ),
            ),
          ],
          child: _page(),
        ),
      );
      await _toggleEdit(t);
      expect(docs.owner, isNull);
      await _tap(t, '测试字段');
      expect(c.read(configOverridesProvider).profiles.keys, ['9:first-owner']);
      expect(
        t
            .widget<ConfigSwitchTile>(
              find.widgetWithText(ConfigSwitchTile, '测试字段'),
            )
            .readOnly,
        false,
      );
      await _toggleEdit(t);
      await _tap(t, '恢复默认');
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );
  testWidgets(
    'single reset removes a YAML-only leaf without an empty fields entry',
    (t) async {
      final c = await mountConfigPage(
        t,
        _page(),
        edits: const ConfigOverrides.empty().setYamlPatch(
          configTestScope,
          'dns: {ipv6: true}',
        ),
      );
      await t.tap(find.byTooltip('恢复订阅默认'));
      await t.pumpAndSettle();
      await _tap(t, '解除高级覆写控制');
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );

  testWidgets('option selection is readable on every light and dark palette', (
    t,
  ) async {
    final typography = buildSlclashTextTheme();
    final themes = [
      for (final preset in StaticThemeSpec.values)
        SurgeTheme.fromColors(preset.colors, stateColors: preset.stateColors),
      for (final brightness in Brightness.values)
        SurgeTheme.fromColorScheme(
          ColorScheme.fromSeed(
            seedColor: Colors.deepOrange,
            brightness: brightness,
          ),
        ),
    ];
    for (final surge in themes) {
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            key: ValueKey((surge.family, surge.brightness)),
            theme: ThemeData(
              brightness: surge.brightness,
              textTheme: typography,
              extensions: [surge, SurgeTypography.fromTextTheme(typography)],
            ),
            home: Scaffold(
              body: ConfigOptionDialog<int>(
                title: '语言',
                selected: 1,
                options: const [
                  ('系统', '', 0),
                  ('简体中文', '说明', 1),
                  ('English', '', 2),
                ],
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final selected = find.text('简体中文');
      final fill = t
          .widgetList<Container>(
            find.ancestor(of: selected, matching: find.byType(Container)),
          )
          .firstWhere((c) => c.color != null)
          .color!;
      final base = SurgeTheme.of(t.element(selected)).card;
      final separation =
          (base.computeLuminance() + .05) / (fill.computeLuminance() + .05);
      expect(separation < 1 ? 1 / separation : separation, greaterThan(1.1));
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).shape == BoxShape.circle,
        ),
        findsOneWidget,
      );
      for (final label in [selected, find.text('说明')]) {
        final text = t.widget<Text>(label).style!.color!;
        final ratio =
            (text.computeLuminance() + .05) / (fill.computeLuminance() + .05);
        expect(ratio < 1 ? 1 / ratio : ratio, greaterThanOrEqualTo(4.5));
      }
      expect(t.takeException(), isNull);
    }
  });

  testWidgets(
    'editConfigOverrides blocks non-whitelist global writes and keeps whitelisted writes working',
    (t) async {
      final c = await mountConfigPage(
        t,
        ConfigScopePage(
          title: '网络',
          keys: const {'ipv6', 'mixed-port'},
          builder: (context, data) {
            final common = data.shared;
            return [
              ConfigSection.general('通用设置', [
                ConfigSelectTile(
                  title: '非法全局',
                  onTap: () => common.save({'ipv6': true}),
                ),
                ConfigSelectTile(
                  title: '端口',
                  onTap: () => common.save({'mixed-port': 0}),
                ),
              ]),
            ];
          },
        ),
        edits: const ConfigOverrides.empty().setField('mixed-port', 12001),
      );
      await _tap(t, '非法全局');
      expect(c.read(configOverridesProvider).global, {'mixed-port': 12001});
      await _tap(t, '端口');
      expect(c.read(configOverridesProvider).global, isEmpty);
    },
  );

  testWidgets(
    'a transient empty preview keeps same-source rows mounted and locked',
    (t) async {
      var missing = false;
      late ProviderContainer nested;
      await mountConfigPage(
        t,
        ProviderScope(
          overrides: [
            effectiveConfigProvider.overrideWith(
              (ref) async => missing
                  ? null
                  : synthesizeEffectiveConfig(
                      source: const {},
                      scopeKey: configTestScope,
                    ),
            ),
          ],
          child: Builder(
            builder: (context) {
              nested = ProviderScope.containerOf(context, listen: false);
              return _page();
            },
          ),
        ),
      );
      final row = t.element(find.text('测试字段'));
      missing = true;
      nested.invalidate(effectiveConfigProvider);
      await t.pumpAndSettle();
      expect(t.element(find.text('测试字段')), same(row));
      expect(find.text('测试字段').hitTestable(), findsNothing);
      missing = false;
      await _tap(t, '无法读取订阅，点此重试');
      expect(t.element(find.text('测试字段')), same(row));
    },
  );

  testWidgets(
    'the first profile edit keeps mounted rows while a shared preview loads',
    (t) async {
      final pending = Completer<void>();
      final c = await mountConfigPage(
        t,
        ProviderScope(
          overrides: [
            sharedEffectiveConfigProvider.overrideWith((ref) async {
              await pending.future;
              return synthesizeEffectiveConfig(
                source: const {},
                scopeKey: configTestScope,
              );
            }),
          ],
          child: _page(),
        ),
      );
      final row = t.element(find.text('测试字段'));
      c.read(configOverridesProvider.notifier).value = edits;
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(t.element(find.text('测试字段')), same(row));
      pending.complete();
      await t.pumpAndSettle();
      expect(t.element(find.text('测试字段')), same(row));
    },
  );

  testWidgets(
    'English locale localizes badges, reset tooltip and YAML conflict dialog',
    (t) async {
      final c = await mountConfigPage(
        t,
        _page(),
        locale: const Locale('en'),
        edits: const ConfigOverrides.empty().setYamlPatch(
          configTestScope,
          'dns: {ipv6: true}',
        ),
      );
      expect(find.text('Modified'), findsOneWidget);
      expect(find.byTooltip('Reset to profile default'), findsOneWidget);
      expect(find.text('已修改'), findsNothing);
      expect(find.byTooltip('恢复订阅默认'), findsNothing);
      await t.tap(find.byTooltip('Reset to profile default'));
      await t.pumpAndSettle();
      expect(find.text('Release YAML override'), findsWidgets);
      expect(find.text('解除高级覆写控制'), findsNothing);
      await _tap(t, 'Release YAML override');
      expect(c.read(configOverridesProvider).profiles, isEmpty);
    },
  );
}
