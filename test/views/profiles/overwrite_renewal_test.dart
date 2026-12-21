import 'package:fl_clash/widgets/widgets.dart' show SurgeSwitch;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/views/profiles/overwrite/renewal.dart';
import 'package:fl_clash/views/profiles/overwrite/standard.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/groups.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/rules.dart';

import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
  ];
  @override
  void updateProfile(int profileId, Profile Function(Profile) builder) {
    state = [builder(state.single)];
  }
}

class _MemoryRules extends ProfileCustomRules {
  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(_custom);

  @override
  void order(int oldIndex, int newIndex) {
    final moved = [...value];
    final item = moved.removeAt(oldIndex);
    moved.insert(oldIndex < newIndex ? newIndex - 1 : newIndex, item);
    value = moved;
  }

  @override
  Future<void> delAll(List<Rule> selected) async {
    value = value.where((r) => !selected.contains(r)).toList();
  }
}

class _Disabled extends ProfileDisabledRuleIds {
  @override
  Stream<List<int>> build(int profileId) => Stream.value([2]);
  @override
  Future<void> setDisabled(Rule rule, bool disabled) async {
    value = disabled
        ? [...value, rule.id]
        : value.where((i) => i != rule.id).toList();
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget page, {
  double scale = 1,
  double width = 384,
  bool duplicateScript = false,
  bool dark = false,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(_Profiles.new),
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      clashConfigProvider(7).overrideWith((ref) async => const ClashConfig()),
      profileAddedRulesProvider(
        7,
      ).overrideWithBuild((_, _) => Stream.value(_rules.take(4).toList())),
      globalRulesProvider.overrideWithBuild((_, _) => Stream.value(_rules)),
      profileDisabledRuleIdsProvider(7).overrideWith(_Disabled.new),
      profileCustomRulesProvider(7).overrideWith(_MemoryRules.new),
      proxyGroupsProvider(7).overrideWithBuild((_, _) => Stream.value(_groups)),
      customRulesCountProvider(
        7,
      ).overrideWith((ref) => Stream.value(_custom.length)),
      proxyGroupsCountProvider(
        7,
      ).overrideWith((ref) => Stream.value(_groups.length)),
      scriptsProvider.overrideWithBuild(
        (_, _) => Stream.value([
          Script(id: 9, label: '本地分流', lastUpdateTime: DateTime(2025)),
          Script(
            id: 10,
            label: duplicateScript ? '本地分流' : '出行配置',
            lastUpdateTime: DateTime(2025),
          ),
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

const _home = OverwriteView(profileId: 7, renewal: true);
const _global = EditGlobalAddedRules(7, renewal: true);
const _proxyGroups = CustomProxyGroupsView(7, renewal: true);
const _customRules = CustomRulesView(7, renewal: true);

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
  _testPage('custom rules move to tail, cancel and confirm full deletion', (
    tester,
  ) async {
    final container = await _mount(tester, _customRules);
    final provider = profileCustomRulesProvider(7);
    final reorder = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    reorder.onReorderItem!(0, _custom.length - 1);
    await tester.pumpAndSettle();
    final expected = [..._custom.skip(1), _custom.first];
    expect(container.read(provider).value, expected);
    await tester.tap(find.byType(SurgeSelectIndicator).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(SurgeIcons.selectAll));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(SurgeIcons.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(container.read(provider).value, expected);
    await tester.tap(find.byIcon(SurgeIcons.delete));
    await tester.pumpAndSettle();
    final labels = AppLocalizations.of(
      tester.element(find.byType(CustomRulesView)),
    );
    await tester.tap(find.text(labels.confirm));
    await tester.pumpAndSettle();
    expect(container.read(provider).value, isEmpty);
  });
  _testPage('same-label scripts remain distinguishable and selectable by ID', (
    tester,
  ) async {
    final container = await _mount(tester, _home, duplicateScript: true);
    await tester.tap(find.text('脚本'));
    await tester.pumpAndSettle();
    expect(find.text('本地分流 · #9'), findsOneWidget);
    await tester.tap(find.text('本地分流 · #10'));
    await tester.pumpAndSettle();
    expect(container.read(profileProvider(7))?.scriptId, 10);
  });
  _testPage('modes display different scopes and preserve script selection', (
    tester,
  ) async {
    final c = await _mount(tester, _home);
    expect(find.text('全局附加规则'), findsOneWidget);
    expect(find.text('本订阅附加规则'), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    await tester.tap(find.text('脚本'));
    await tester.pumpAndSettle();
    expect(find.text('当前脚本 · 本地分流'), findsNothing);
    expect(find.text('本地分流'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('出行配置'));
    await tester.pumpAndSettle();
    expect(c.read(profileProvider(7))?.scriptId, 10);
    await tester.tap(find.text('出行配置'));
    await tester.pumpAndSettle();
    expect(c.read(profileProvider(7))?.scriptId, isNull);
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    expect(find.text('策略组'), findsOneWidget);
    expect(find.text('规则'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  _testPage(
    'global enable state follows disabled IDs without editing the rule',
    (tester) async {
      final c = await _mount(tester, _global);
      expect(find.textContaining('已停用'), findsOneWidget);
      await tester.tap(find.text('ads.example.net'));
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
  for (final (i, page) in [
    _home,
    _global,
    _proxyGroups,
    _customRules,
  ].indexed) {
    _testPage('page $i allows large dark text on narrow screens', (
      tester,
    ) async {
      await _mount(tester, page, width: 320, scale: 1.6, dark: true);
      expect(find.byType(OverwriteRow), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
