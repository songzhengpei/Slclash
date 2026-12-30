import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/tailscale_proxy_picker.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PickerHost extends StatefulWidget {
  const _PickerHost({
    required this.scope,
    required this.initialSelected,
    required this.onPicked,
  });

  final String? scope;
  final String initialSelected;
  final ValueChanged<String> onPicked;

  @override
  State<_PickerHost> createState() => _PickerHostState();
}

class _PickerHostState extends State<_PickerHost> {
  late String _selected = widget.initialSelected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: TailscaleDialerTile(
        scope: widget.scope,
        selected: _selected,
        onSelected: (value) {
          widget.onPicked(value);
          setState(() => _selected = value);
        },
      ),
    );
  }
}

Future<void> _mount(
  WidgetTester tester, {
  required Widget home,
  List<Group> groups = const [],
  bool english = false,
  bool dark = false,
  bool narrow = false,
}) async {
  final size = narrow ? const Size(320, 690) : const Size(384, 824);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      isMobileViewProvider.overrideWithValue(true),
      groupsProvider.overrideWithBuild((_, _) => groups),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);

  final spec = dark
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(narrow ? 1.2 : 1),
          ),
          child: child!,
        ),
        locale: english ? const Locale('en') : const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'filters excluded and hidden entries, selects group, node, or direct, and skips no-op selection',
    (tester) async {
      final picked = <String>[];
      const groups = [
        Group(
          name: 'GLOBAL',
          type: GroupType.Selector,
          all: [Proxy(name: 'NodeA', type: 'Shadowsocks')],
        ),
        Group(
          name: 'HiddenGroup',
          type: GroupType.Selector,
          hidden: true,
          all: [Proxy(name: 'HiddenLeaf', type: 'Trojan')],
        ),
        Group(
          name: 'ProxyGroup',
          type: GroupType.Selector,
          now: 'NodeA',
          all: [
            Proxy(name: 'NodeA', type: 'Shadowsocks'),
            Proxy(name: 'DIRECT', type: 'Direct'),
            Proxy(name: 'REJECT', type: 'Reject'),
            Proxy(name: 'REJECT-DROP', type: 'RejectDrop'),
            Proxy(name: 'PASS', type: 'Pass'),
            Proxy(name: 'sl-home-relay', type: 'Direct'),
          ],
        ),
        Group(
          name: 'AutoFast',
          type: GroupType.URLTest,
          now: 'DIRECT',
          all: [
            Proxy(name: 'NodeB', type: 'VMess'),
            Proxy(name: 'ProxyGroup', type: 'Selector'),
          ],
        ),
        Group(name: 'sl-home-self', type: GroupType.Selector),
      ];

      await _mount(
        tester,
        groups: groups,
        home: _PickerHost(
          scope: 'current',
          initialSelected: '',
          onPicked: picked.add,
        ),
      );

      expect(find.text('连接通道'), findsOneWidget);
      expect(find.text('直连'), findsOneWidget);

      await _press(tester, '连接通道');
      expect(find.byType(CommonDialog), findsOneWidget);
      expect(
        find.text('仅通过所选代理连接控制服务器与中继（DERP），直连打洞仍走本机网络。'),
        findsOneWidget,
      );
      expect(find.text('策略组'), findsOneWidget);
      expect(find.text('节点'), findsOneWidget);

      for (final excluded in [
        'GLOBAL',
        'HiddenGroup',
        'DIRECT',
        'REJECT',
        'REJECT-DROP',
        'PASS',
        'sl-home-self',
        'sl-home-relay',
      ]) {
        expect(find.text(excluded), findsNothing, reason: excluded);
      }

      expect(find.text('ProxyGroup'), findsOneWidget);
      expect(find.text('AutoFast'), findsOneWidget);
      // NodeA appears once as ProxyGroup's active detail and once under Nodes.
      expect(find.text('NodeA'), findsNWidgets(2));
      expect(find.text('Shadowsocks'), findsOneWidget);
      expect(find.text('NodeB'), findsOneWidget);
      expect(find.text('VMess'), findsOneWidget);
      expect(find.text('HiddenLeaf'), findsOneWidget);

      await _press(tester, 'ProxyGroup');
      expect(find.byType(CommonDialog), findsNothing);
      expect(picked, ['ProxyGroup']);
      expect(find.text('ProxyGroup'), findsOneWidget);

      // Re-selecting the current proxy closes the dialog without firing callback.
      await _press(tester, '连接通道');
      await _press(tester, 'ProxyGroup');
      expect(find.byType(CommonDialog), findsNothing);
      expect(picked, ['ProxyGroup']);

      // Selecting a leaf node updates the tile and reports the node name.
      await _press(tester, '连接通道');
      await _press(tester, 'NodeB');
      expect(picked, ['ProxyGroup', 'NodeB']);
      expect(find.text('NodeB'), findsOneWidget);

      // Switching back to Direct emits an empty string.
      await _press(tester, '连接通道');
      await _press(tester, '直连');
      expect(picked, ['ProxyGroup', 'NodeB', '']);
      expect(find.text('直连'), findsOneWidget);
    },
  );

  testWidgets(
    'collapses more than 12 nodes by default, toggles expansion, and auto-expands when a node is selected',
    (tester) async {
      final picked = <String>[];
      final manyNodes = [
        for (var i = 1; i <= 14; i++)
          Proxy(
            name: 'Node-${i.toString().padLeft(2, '0')}',
            type: 'VLESS',
          ),
      ];
      final groups = [
        Group(name: 'MainGroup', type: GroupType.Selector, all: manyNodes),
      ];

      await _mount(
        tester,
        groups: groups,
        home: _PickerHost(
          scope: 'current',
          initialSelected: '',
          onPicked: picked.add,
        ),
      );

      await _press(tester, '连接通道');
      expect(find.text('MainGroup'), findsOneWidget);
      expect(find.text('节点 (14)'), findsOneWidget);
      expect(find.text('Node-01'), findsNothing);

      await _press(tester, '节点 (14)');
      expect(find.text('Node-01'), findsOneWidget);
      await _press(tester, 'Node-14');
      expect(picked, ['Node-14']);
      expect(find.text('Node-14'), findsOneWidget);

      // Re-opening while a leaf node is selected expands the node list automatically.
      await _press(tester, '连接通道');
      expect(find.text('节点 (14)'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(CommonDialog),
          matching: find.text('Node-14'),
        ),
        findsOneWidget,
      );
      await _press(tester, '取消');
      expect(find.byType(CommonDialog), findsNothing);
    },
  );

  testWidgets('shows empty state when no proxy groups are loaded', (
    tester,
  ) async {
    final picked = <String>[];
    await _mount(
      tester,
      groups: const [],
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTailscaleProxyPicker(
              context: context,
              groups: const [],
              selected: '',
              onSelected: picked.add,
            ),
            child: const Text('Open Picker'),
          ),
        ),
      ),
    );

    await _press(tester, 'Open Picker');
    expect(find.text('直连'), findsOneWidget);
    expect(find.text('策略组'), findsNothing);
    expect(find.text('节点'), findsNothing);
    expect(
      find.text('当前暂无可用代理组，加载或启动订阅后可选择。'),
      findsOneWidget,
    );
    await _press(tester, '直连');
    expect(picked, isEmpty);
  });

  testWidgets(
    'shows missing proxy fallback subtitle and stays read-only when scope is null',
    (tester) async {
      const groups = [Group(name: 'ProxyGroup', type: GroupType.Selector)];

      await _mount(
        tester,
        groups: groups,
        home: Scaffold(
          body: TailscaleDialerTile(
            scope: 'current',
            selected: 'RemovedGroup',
            onSelected: (_) {},
          ),
        ),
      );
      expect(find.text('RemovedGroup（未找到，已直连）'), findsOneWidget);

      await _mount(
        tester,
        groups: groups,
        home: Scaffold(
          body: TailscaleDialerTile(
            scope: null,
            selected: 'ProxyGroup',
            onSelected: (_) {},
          ),
        ),
      );
      expect(find.text('直连'), findsOneWidget);
      await _press(tester, '连接通道');
      expect(find.byType(CommonDialog), findsNothing);
    },
  );

  testWidgets(
    'renders English labels and selects proxy cleanly in dark narrow viewport',
    (tester) async {
      final picked = <String>[];
      const groups = [
        Group(
          name: 'ProxyGroup',
          type: GroupType.Selector,
          now: 'Tokyo-01',
          all: [Proxy(name: 'Tokyo-01', type: 'Trojan')],
        ),
      ];

      await _mount(
        tester,
        groups: groups,
        english: true,
        dark: true,
        narrow: true,
        home: _PickerHost(
          scope: 'current',
          initialSelected: 'GhostProxy',
          onPicked: picked.add,
        ),
      );

      expect(find.text('Connection via'), findsOneWidget);
      expect(find.text('GhostProxy (not found, direct)'), findsOneWidget);

      await _press(tester, 'Connection via');
      expect(
        find.text(
          'Only control and DERP traffic use this proxy; direct peer-to-peer UDP stays direct.',
        ),
        findsOneWidget,
      );
      expect(find.text('Direct'), findsOneWidget);
      expect(find.text('Proxy groups'), findsOneWidget);
      expect(find.text('Nodes'), findsOneWidget);
      expect(find.text('ProxyGroup'), findsOneWidget);

      await _press(tester, 'Tokyo-01');
      expect(picked, ['Tokyo-01']);
      expect(find.text('Tokyo-01'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
