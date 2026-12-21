import 'package:fl_clash/features/overwrite/rule.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/groups.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/proxies.dart';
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
Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget page, {
  double scale = 1,
  double width = 384,
  bool dark = false,
  Rule? rule,
  List<ProxyGroup> groups = _groups,
  List<String>? selectedProxies,
  ValueChanged<Rule?>? onSubmitted,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      clashConfigProvider(7).overrideWith(
        (ref) async => const ClashConfig(
          proxyProviders: ['主订阅', '流媒体专线'],
          ruleProviders: ['局域网', '影音规则'],
          subRules: ['直连', '分流'],
        ),
      ),
      proxyGroupsProvider(7).overrideWithBuild((_, _) => Stream.value(groups)),
      proxyGroupProvider.overrideWithBuild(
        (_, _) => ProxyGroup(
          id: 1,
          name: '周末影音',
          type: GroupType.Selector,
          proxies: selectedProxies ??
              const ['DIRECT', '香港专线 01', '开发与代码托管 · 跨区域高可用备用线路 07'],
          use: ['主订阅'],
        ),
      ),
      ruleProvider.overrideWithBuild(
        (_, _) =>
            rule ??
            const Rule(
              id: 1,
              ruleAction: RuleAction.IP_CIDR,
              content: '192.0.2.0/24',
              ruleTarget: '香港专线 01',
              noResolve: true,
            ),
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
          builder: (context) {
            globalState.measure = Measure.of(context, scale);
            return Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    if (onSubmitted != null) {
                      showDialog<Rule>(
                        context: context,
                        builder: (_) => page,
                      ).then(onSubmitted);
                      return;
                    }
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      builder: (context) => MediaQuery(
                        data: MediaQuery.of(
                          context,
                        ).copyWith(textScaler: TextScaler.linear(scale)),
                        child: SheetProvider(
                          type: SheetType.bottomSheet,
                          child: ProfileIdProvider(profileId: 7, child: page),
                        ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return container;
}

const _group = AddOrEditProxyGroupNestedSheet(renewal: true);
const _rule = AddOrEditRuleNestedSheet(renewal: true);
Future<void> _tap(WidgetTester tester, String label) async {
  final item = find.text(label).first;
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void _case(String title, Future<void> Function(WidgetTester) body) {
  testWidgets(title, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox());
    }
  });
}

void main() {
  for (final (renew, selected, expected) in [
    (true, <String>[], ['DIRECT', 'REJECT']),
    (true, ['DIRECT'], ['REJECT']),
    (true, ['REJECT'], ['DIRECT']),
    (true, ['DIRECT', 'REJECT'], <String>[]),
    (false, <String>[], <String>[]),
  ]) {
    _case('base targets only, renewal=$renew selected=$selected', (tester) async {
      final container = await _mount(
        tester,
        AddProxiesView(renewEmpty: renew),
        groups: const [],
        selectedProxies: selected,
      );
      expect(find.byType(NullStatus), expected.isEmpty ? findsOneWidget : findsNothing);
      final rows = find.byWidgetPredicate(
        (widget) => widget is Text && RuleTarget.baseTargets.contains(widget.data),
      );
      expect(tester.widgetList<Text>(rows).map((row) => row.data), expected);
      expect(container.read(proxyGroupProvider).proxies, selected);
    });
  }

  _case('back before the animation ends commits the pending group choice once', (tester) async {
    final c = await _mount(tester, _group);
    final labels = tester.element(find.byType(_group.runtimeType)).appLocalizations;
    await _tap(tester, labels.selectProxyProviders);
    await _tap(tester, labels.add);
    expect(c.read(proxyGroupProvider).use, isNot(contains('流媒体专线')));
    await tester.tap(find.byIcon(SurgeIcons.add).first);
    await tester.tap(find.byIcon(SurgeIcons.back).first);
    await tester.pump();
    final saved = c.read(proxyGroupProvider).use;
    expect(saved, contains('流媒体专线'));
    await tester.pumpAndSettle();
    expect(c.read(proxyGroupProvider).use, saved);
    expect(tester.takeException(), isNull);
  });
  _case('group edit keeps one glass surface and draft on nested routes', (
    tester,
  ) async {
    final c = await _mount(tester, _group);
    final l = tester.element(find.byType(_group.runtimeType)).appLocalizations;
    expect(find.byType(SheetSurface), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l.general)).dx,
      tester.getTopLeft(find.text(l.name)).dx,
    );
    expect(find.byIcon(SurgeIcons.expand), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '草稿');
    await _tap(tester, l.selectProxies);
    expect(find.byType(SheetSurface), findsOneWidget);
    expect(find.byIcon(SurgeIcons.reorderGrip), findsWidgets);
    await _tap(tester, l.add);
    expect(find.byType(SheetSurface), findsOneWidget);
    await tester.tap(find.byIcon(SurgeIcons.back).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(SurgeIcons.back).first);
    await tester.pumpAndSettle();
    expect(c.read(proxyGroupProvider).name, '草稿');
    await _tap(tester, l.selectProxyProviders);
    expect(find.text('编辑代理集'), findsOneWidget);
    expect(find.text('主订阅'), findsOneWidget);
    await _tap(tester, l.add);
    expect(find.text('流媒体专线'), findsOneWidget);
  });
  _case('type and target selection return to same rule', (tester) async {
    final c = await _mount(tester, _rule, dark: true);
    final l = tester.element(find.byType(_rule.runtimeType)).appLocalizations;
    expect(find.byType(SheetSurface), findsOneWidget);
    expect(find.text(l.proxyType), findsNothing);
    expect(
      tester.getTopLeft(find.text(l.basicInfo)).dx,
      tester.getTopLeft(find.text('规则类型')).dx,
    );
    await _tap(tester, '规则类型');
    expect(find.text('规则类型'), findsOneWidget);
    expect(find.text('用正则表达式匹配域名'), findsOneWidget);
    expect(find.byType(SurgeSelectIndicator), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.selected == true,
      ),
      findsOneWidget,
    );
    await _tap(tester, RuleAction.DOMAIN.name);
    await _tap(tester, l.splitStrategy);
    expect(
      tester.getTopLeft(find.text(l.basicStrategy)).dx,
      tester.getTopLeft(find.text('DIRECT')).dx,
    );
    expect(tester.getTopLeft(find.text('DIRECT')).dx, 28);
    await _tap(tester, 'DIRECT');
    expect(c.read(ruleProvider).ruleTarget, 'DIRECT');
    expect(c.read(ruleProvider).ruleAction, RuleAction.DOMAIN);
  });

  _case('rule provider can be selected with large text', (tester) async {
    final c = await _mount(
      tester,
      _rule,
      width: 320,
      scale: 1.4,
      rule: const Rule(
        id: 2,
        ruleAction: RuleAction.RULE_SET,
        ruleProvider: '局域网',
        ruleTarget: 'DIRECT',
      ),
    );
    final l = tester.element(find.byType(_rule.runtimeType)).appLocalizations;
    expect(find.text(l.delete), findsNothing);
    await _tap(tester, l.ruleSet);
    await _tap(tester, '影音规则');
    expect(c.read(ruleProvider).ruleProvider, '影音规则');
  });
  _case('subrule updates remain in the editor', (tester) async {
    final c = await _mount(
      tester,
      _rule,
      rule: const Rule(
        id: 2,
        ruleAction: RuleAction.SUB_RULE,
        subRule: '直连',
        content: 'example.org',
      ),
    );
    final l = tester.element(find.byType(_rule.runtimeType)).appLocalizations;
    await _tap(tester, l.subRule);
    await _tap(tester, '分流');
    expect(c.read(ruleProvider).subRule, '分流');
  });

  _case('standard editor keeps validation, source and no-resolve values', (
    tester,
  ) async {
    Rule? submitted;
    await _mount(
      tester,
      const AddOrEditRuleDialog(
        renewal: true,
        rule: Rule(
          id: 2,
          ruleAction: RuleAction.IP_CIDR,
          content: '192.0.2.0/24',
          ruleTarget: 'DIRECT',
          noResolve: true,
        ),
      ),
      onSubmitted: (rule) {
        submitted = rule;
      },
    );
    final l = tester.element(find.byType(AddOrEditRuleDialog)).appLocalizations;
    await tester.enterText(find.byType(TextFormField).first, '');
    await _tap(tester, l.confirm);
    expect(submitted, isNull);
    await tester.enterText(find.byType(TextFormField).first, '198.51.100.0/24');
    await tester.tap(find.byType(SurgeSwitch).first);
    await tester.pumpAndSettle();
    await _tap(tester, l.confirm);
    expect(submitted?.src, isTrue);
    expect(submitted?.noResolve, isTrue);
    expect(submitted?.content, '198.51.100.0/24');
  });
}
