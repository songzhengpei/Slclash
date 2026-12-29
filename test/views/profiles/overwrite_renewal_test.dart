import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:fl_clash/views/config/yaml_studio_page.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/groups.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/rules.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/views/profiles/overwrite/renewal.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart' show SurgeSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../yaml_studio_harness.dart' show StudioDocuments;

const _groups = [
  ProxyGroup(id: 1, name: '自动选择', type: GroupType.URLTest),
  ProxyGroup(id: 2, name: '影音流媒体', type: GroupType.Selector),
  ProxyGroup(id: 3, name: '香港专线 01', type: GroupType.Fallback),
  ProxyGroup(id: 4, name: '日本专线 02', type: GroupType.Selector),
  ProxyGroup(id: 5, name: '新加坡专线 03', type: GroupType.LoadBalance),
  ProxyGroup(id: 6, name: '开发与代码托管 · 跨区域高可用备用线路 07', type: GroupType.Fallback),
  ProxyGroup(id: 7, name: '本地网络', type: GroupType.Selector, hidden: true),
];
const _rules = [
  Rule(
    id: 1,
    ruleAction: RuleAction.DOMAIN_SUFFIX,
    content: 'example.org',
    ruleTarget: 'DIRECT',
  ),
  Rule(
    id: 2,
    ruleAction: RuleAction.DOMAIN,
    content: 'ads.example.net',
    ruleTarget: 'REJECT',
  ),
  Rule(
    id: 3,
    ruleAction: RuleAction.IP_CIDR,
    content: '192.0.2.0/24',
    ruleTarget: 'DIRECT',
    noResolve: true,
  ),
  Rule(
    id: 4,
    ruleAction: RuleAction.DOMAIN_KEYWORD,
    content: 'stream',
    ruleTarget: 'MATCH',
  ),
  Rule(
    id: 5,
    ruleAction: RuleAction.DOMAIN,
    content: 'assets.static.development.example.com',
    ruleTarget: 'DIRECT',
  ),
  Rule(
    id: 6,
    ruleAction: RuleAction.GEOIP,
    content: 'CN',
    ruleTarget: 'DIRECT',
  ),
];
final _custom = [
  ..._rules.take(3),
  _rules[3].copyWith(ruleTarget: '影音流媒体'),
  _rules[4].copyWith(ruleTarget: _groups[5].name),
  _rules[5],
  const Rule(
    id: 7,
    ruleAction: RuleAction.RULE_SET,
    ruleProvider: 'media',
    ruleTarget: '旧线路',
  ),
  const Rule(id: 8, ruleAction: RuleAction.MATCH, ruleTarget: '自动选择'),
];

class _Profiles extends Profiles {
  @override
  List<Profile> build() => const [
    Profile(
      id: 7,
      label: '示例订阅',
      autoUpdateDuration: Duration.zero,
      scriptId: 9,
    ),
    Profile(
      id: 8,
      label: '备用订阅',
      autoUpdateDuration: Duration.zero,
      overwriteType: OverwriteType.custom,
      scriptId: 10,
    ),
  ];

  @override
  void updateProfile(int profileId, Profile Function(Profile) builder) {
    state = [
      for (final p in state)
        if (p.id == profileId) builder(p) else p,
    ];
  }
}

class _Disabled extends ProfileDisabledRuleIds {
  @override
  Stream<List<int>> build(int profileId) => Stream.value([2]);
  @override
  void put(int id) {
    value = [...value, id];
  }

  @override
  void del(int id) {
    value = value.where((i) => i != id).toList();
  }
}

class _ApplyRecorder extends SettingsApply {
  final notifications = <int>[];

  @override
  SettingsApplyStatus build() =>
      const SettingsApplyStatus(SettingsApplyPhase.idle);

  @override
  void savedEdit(int profileId, Future<void> Function() rollback) {
    notifications.add(profileId);
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget page, {
  double scale = 1,
  double width = 384,
  bool dark = false,
  ConfigOverrides edits = const ConfigOverrides.empty(),
  _ApplyRecorder? recorder,
  Stream<List<Rule>>? activeRules,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  final tempDir = await Directory.systemTemp.createTemp('overwrite_ui_');
  AppPath.useDirectoryForTesting(tempDir);
  addTearDown(() async {
    AppPath.resetForTesting();
    await tempDir.delete(recursive: true);
    await tester.binding.setSurfaceSize(null);
  });
  final docs = StudioDocuments()..owner = '7:owner';
  final container = ProviderContainer(
    overrides: [
      if (recorder != null) settingsApplyProvider.overrideWith(() => recorder),
      profilesStreamProvider.overrideWith(
        (_) => Stream.value(const [
          Profile(
            id: 7,
            label: '示例订阅',
            autoUpdateDuration: Duration.zero,
            scriptId: 9,
          ),
          Profile(
            id: 8,
            label: '备用订阅',
            autoUpdateDuration: Duration.zero,
            overwriteType: OverwriteType.custom,
            scriptId: 10,
          ),
        ]),
      ),
      addedRulesStreamProvider(
        7,
      ).overrideWith((_) => activeRules ?? Stream.value(_rules.take(4).toList())),
      addedRulesStreamProvider(8).overrideWith((_) => Stream.value(const [])),
      profilesProvider.overrideWith(_Profiles.new),
      currentProfileIdProvider.overrideWithBuild((_, _) => 7),
      overrideScopeProvider.overrideWith((_) async => '7:owner'),
      configOverridesProvider.overrideWithBuild((_, _) => edits),
      yamlDocumentsProvider.overrideWithValue(docs),
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      clashConfigProvider(7).overrideWith((ref) async => const ClashConfig()),
      clashConfigProvider(8).overrideWith((ref) async => const ClashConfig()),
      profileAddedRulesProvider(
        7,
      ).overrideWithBuild((_, _) => Stream.value(_rules.take(4).toList())),
      profileAddedRulesProvider(
        8,
      ).overrideWithBuild((_, _) => Stream.value(const [])),
      globalRulesProvider.overrideWithBuild((_, _) => Stream.value(_rules)),
      profileDisabledRuleIdsProvider(7).overrideWith(_Disabled.new),
      profileDisabledRuleIdsProvider(8).overrideWith(_Disabled.new),
      profileCustomRulesProvider(
        7,
      ).overrideWithBuild((_, _) => Stream.value(_custom)),
      profileCustomRulesProvider(
        8,
      ).overrideWithBuild((_, _) => Stream.value(_custom)),
      proxyGroupsProvider(7).overrideWithBuild((_, _) => Stream.value(_groups)),
      proxyGroupsProvider(8).overrideWithBuild((_, _) => Stream.value(_groups)),
      customRulesCountProvider(
        7,
      ).overrideWith((ref) => Stream.value(_custom.length)),
      customRulesCountProvider(
        8,
      ).overrideWith((ref) => Stream.value(_custom.length)),
      proxyGroupsCountProvider(
        7,
      ).overrideWith((ref) => Stream.value(_groups.length)),
      proxyGroupsCountProvider(
        8,
      ).overrideWith((ref) => Stream.value(_groups.length)),
      scriptsProvider.overrideWithBuild(
        (_, _) => Stream.value([
          Script(id: 9, label: '本地分流', lastUpdateTime: DateTime(2025)),
          Script(id: 10, label: '出行配置', lastUpdateTime: DateTime(2025)),
        ]),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: globalState.navigatorKey,
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        locale: const Locale('zh', 'CN'),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: page,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

const _home = OverwriteView(profileId: 7);
const _proxyGroups = CustomProxyGroupsView(7);
const _customRules = CustomRulesView(7);

void _testPage(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox());
    }
  });
}

void main() {
  _testPage(
    'stackable view shows target profile, script and rules together without custom tab',
    (tester) async {
      final c = await _mount(tester, _home);
      expect(find.text('示例订阅'), findsOneWidget);
      expect(find.text('当前使用'), findsOneWidget);
      expect(find.text('自定义'), findsNothing);
      expect(find.text('启用脚本'), findsNothing);
      expect(find.text('启用标准'), findsNothing);
      expect(find.byType(SurgeSlidingTrack<OverwriteType>), findsNothing);

      expect(find.byType(ScriptsView), findsOneWidget);
      expect(find.textContaining('当前绑定：本地分流'), findsOneWidget);
      expect(find.text('解绑'), findsOneWidget);

      expect(
        tester
            .widgetList<AddedRulesView>(
              find.byType(AddedRulesView, skipOffstage: false),
            )
            .map((w) => w.shared)
            .toList(),
        [false, true],
      );
      expect(find.text('本订阅附加规则'), findsOneWidget);
      expect(find.textContaining('在脚本后追加，按列表从上到下优先匹配'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('全局附加规则'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('全局附加规则'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AddedRuleRow),
          matching: find.byIcon(SurgeIcons.edit),
        ),
        findsNothing,
      );

      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, 600),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('解绑'));
      await tester.pumpAndSettle();
      expect(c.read(profileProvider(7))?.scriptId, isNull);
      await tester.tap(find.text('出行配置'));
      await tester.pumpAndSettle();
      expect(c.read(profileProvider(7))?.scriptId, 10);
      expect(tester.takeException(), isNull);
    },
  );

  _testPage(
    'switching target profile preserves active profile and custom mode shows migration banner',
    (tester) async {
      final c = await _mount(tester, _home);
      await tester.tap(find.text('示例订阅'));
      await tester.pumpAndSettle();
      expect(find.text('选择要覆写的订阅'), findsOneWidget);
      await tester.tap(find.text('备用订阅'));
      await tester.pumpAndSettle();
      expect(c.read(currentProfileIdProvider), 7);
      expect(find.text('备用订阅'), findsOneWidget);
      expect(find.text('仅编辑'), findsOneWidget);
      expect(find.byType(CommonDialog), findsNothing);
      expect(find.textContaining('已下线的「自定义」模式'), findsOneWidget);
      await tester.tap(find.text('切换至新模式'));
      await tester.pumpAndSettle();
      expect(c.read(profileProvider(8))?.overwriteType, OverwriteType.standard);
      expect(c.read(profileProvider(8))?.scriptId, 10);
      expect(tester.takeException(), isNull);
    },
  );

  _testPage(
    'yamlPatch overriding rules shows inline notice and opens embedded YAML tab',
    (tester) async {
      await _mount(
        tester,
        _home,
        edits: const ConfigOverrides.empty().setYamlPatch(
          '7:owner',
          'rules:\n  - MATCH,DIRECT\n',
        ),
      );
      expect(find.byType(CommonDialog), findsNothing);
      expect(
        find.textContaining('当前规则已被高级 YAML 覆写接管'),
        findsOneWidget,
      );
      await tester.tap(find.text('查看 YAML'));
      await tester.pumpAndSettle();
      expect(find.byType(YamlStudioPage), findsOneWidget);
      expect(find.text('差异对比'), findsOneWidget);
      expect(find.text('生效配置'), findsOneWidget);
      expect(find.text('高级覆写'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  _testPage(
    'dirty active profile displays Apply button and auto-flushes on pop',
    (tester) async {
      final recorder = _ApplyRecorder();
      final rules = StreamController<List<Rule>>();
      addTearDown(rules.close);
      await _mount(
        tester,
        _home,
        recorder: recorder,
        activeRules: rules.stream,
      );
      rules.add([]);
      await tester.pumpAndSettle();
      expect(find.text('立即应用'), findsNothing);
      rules.add(const [
        Rule(id: 1, ruleAction: RuleAction.MATCH, ruleTarget: 'DIRECT'),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('立即应用'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(recorder.notifications, [7]);
    },
  );

  _testPage(
    'global enable state follows disabled IDs without editing the rule',
    (tester) async {
      final c = await _mount(tester, _home);
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(AddedRulesView, skipOffstage: false),
        findsNWidgets(2),
      );
      await tester.tap(find.byType(SurgeSwitch).at(1));
      await tester.pumpAndSettle();
      expect(c.read(profileDisabledRuleIdsProvider(7)).value, isEmpty);
      await tester.tapAt(tester.getCenter(find.byType(SurgeSwitch).first));
      await tester.pumpAndSettle();
      expect(c.read(profileDisabledRuleIdsProvider(7)).value, [1]);
    },
  );
  _testPage('multi-select and long match values keep their full text', (
    tester,
  ) async {
    await _mount(tester, _customRules);
    expect(find.text(_groups[5].name), findsOneWidget);
    expect(find.text(_rules[4].content!), findsOneWidget);
    expect(find.text('IP-CIDR · no-resolve'), findsOneWidget);
    await tester.tap(find.byType(SurgeSelectIndicator).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ads.example.net'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<SurgeSelectIndicator>(find.byType(SurgeSelectIndicator))
          .where((w) => w.selected),
      hasLength(2),
    );
    expect(tester.takeException(), isNull);
  });
  for (final (i, page) in [_home, _proxyGroups, _customRules].indexed) {
    _testPage('page $i allows large dark text on narrow screens', (
      tester,
    ) async {
      await _mount(tester, page, width: 320, scale: 1.6, dark: true);
      if (page == _home) {
        await tester.scrollUntilVisible(
          find.byType(AddedRuleRow),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }
      expect(
        page == _home ? find.byType(AddedRuleRow) : find.byType(OverwriteRow),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
