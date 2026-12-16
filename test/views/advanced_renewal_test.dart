import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> mount(
  WidgetTester tester,
  Widget body, {
  double width = 384,
  double scale = 1,
}) async {
  final text = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  final surge = SurgeTheme.fromColors(
    spec.colors,
    stateColors: spec.stateColors,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: spec.colorScheme,
        textTheme: text,
        extensions: [SurgeTypography.fromTextTheme(text), surge],
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      locale: const Locale('zh', 'CN'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Container(
            color: surge.background,
            width: width,
            height: 560,
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: body,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const packages = [
  Package(
    packageName: 'org.example.calendar',
    label: '日程',
    system: false,
    internet: true,
    lastUpdateTime: 0,
  ),
  Package(
    packageName: 'org.example.reader',
    label: '书架',
    system: false,
    internet: true,
    lastUpdateTime: 0,
  ),
  Package(
    packageName: 'org.example.trip',
    label: '出行助手',
    system: false,
    internet: true,
    lastUpdateTime: 0,
  ),
  Package(
    packageName: 'org.example.music',
    label: '音乐',
    system: false,
    internet: true,
    lastUpdateTime: 0,
  ),
];
const rules = [
  Rule(
    id: 1,
    ruleAction: RuleAction.DOMAIN_SUFFIX,
    content: 'example.org',
    ruleTarget: 'DIRECT',
  ),
  Rule(
    id: 2,
    ruleAction: RuleAction.IP_CIDR,
    content: '192.0.2.0/24',
    ruleTarget: 'REJECT',
    src: true,
    noResolve: true,
  ),
  Rule(
    id: 3,
    ruleAction: RuleAction.DOMAIN,
    content: 'very-long-service-domain-for-layout.example.org',
    ruleTarget: 'DIRECT',
  ),
  Rule(id: 4, ruleAction: RuleAction.MATCH, ruleTarget: 'DIRECT'),
];
Widget access(ScrollController controller, ValueChanged<String> onEvent) =>
    Column(
      children: [
        AccessScopeHeader(
          enabled: true,
          mode: AccessControlMode.acceptSelected,
          count: 2,
          hidden: 1,
          onToggle: () => onEvent('toggle'),
          onFilter: () => onEvent('filter'),
        ),
        Expanded(
          child: AccessPackageList(
            controller: controller,
            packages: packages,
            selected: const ['org.example.calendar', 'org.example.reader'],
            onToggle: onEvent,
          ),
        ),
      ],
    );
Widget ruleList(ValueChanged<String> onEvent, {bool editing = false}) =>
    ReorderableList(
      padding: const EdgeInsets.all(16),
      itemCount: rules.length,
      proxyDecorator: (child, _, _) =>
          Material(type: MaterialType.transparency, child: child),
      onReorderItem: (oldIndex, newIndex) =>
          onEvent('move $oldIndex $newIndex'),
      itemBuilder: (_, i) => AddedRuleRow(
        key: ValueKey(i),
        index: i,
        count: rules.length,
        rule: rules[i],
        editing: editing,
        selected: editing && i == 0,
        onSelect: () => onEvent('select $i'),
        onEdit: () => onEvent('edit $i'),
      ),
    );
Widget scripts(ValueChanged<String> onEvent) {
  const names = ['工作网络覆写', '自定义 DNS', '本地调试'];
  return ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
    children: [
      for (final (i, name) in names.indexed)
        ScriptSummaryRow(
          index: i,
          count: names.length,
          script: Script(
            id: i,
            label: name,
            lastUpdateTime: DateTime.now().subtract(Duration(days: i + 1)),
          ),
          current: i == 0,
          selected: i == 1,
          onSelect: () => onEvent('select $i'),
          onEdit: () => onEvent('edit $i'),
        ),
    ],
  );
}

void main() {
  testWidgets(
    'access keeps filters, mode toggle and visible package selection separate',
    (tester) async {
      final events = <String>[];
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await mount(
        tester,
        access(controller, events.add),
        width: 320,
        scale: 1.2,
      );
      expect(find.text('已保留 1 个未显示的已选应用'), findsOneWidget);
      await tester.tap(find.byIcon(SurgeIcons.tune));
      await tester.tap(find.byType(SurgeSwitch));
      await tester.tap(find.text('org.example.reader'));
      expect(events, ['filter', 'toggle', 'org.example.reader']);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'variable height rules preserve parameters and separate drag, edit and selection',
    (tester) async {
      final events = <String>[];
      await mount(tester, ruleList(events.add));
      expect(find.text('IP-CIDR  ·  src  ·  no-resolve'), findsOneWidget);
      await tester.tap(find.text('example.org'));
      await tester.tap(find.byType(SurgeSelectIndicator).first);
      final grip = find.byType(ReorderableDragStartListener).first;
      final dest =
          tester.getCenter(find.byType(ReorderableDragStartListener).at(2)) +
          const Offset(0, 30);
      final gesture = await tester.startGesture(
        tester.getTopLeft(grip) + const Offset(2, 22),
      );
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.moveTo(dest);
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.moveBy(const Offset(0, 38));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(events.take(2), ['edit 0', 'select 0']);
      expect(events.last, startsWith('move 0 '));
      await mount(
        tester,
        ruleList(events.add, editing: true),
        width: 320,
        scale: 1.3,
      );
      await tester.tap(find.text('example.org'));
      expect(events.last, 'select 0');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('current script and temporary selection are independent', (
    tester,
  ) async {
    final events = <String>[];
    await mount(tester, scripts(events.add), width: 320, scale: 1.2);
    expect(find.text('当前使用'), findsOneWidget);
    await tester.tap(find.text('工作网络覆写'));
    await tester.tap(find.byIcon(SurgeIcons.edit).at(1));
    expect(events, ['select 0', 'edit 1']);
    expect(tester.takeException(), isNull);
  });
}
