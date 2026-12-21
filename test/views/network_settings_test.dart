import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/config/network_trigger_preview.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  bool enabled = true,
  bool renewal = true,
  bool dark = false,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      vpnSettingProvider.overrideWithBuild(
        (_, _) => VpnProps(
          smartAutoStop: enabled,
          smartAutoStopNetworks: const ['192.0.2.0/24'],
          smartAutoStopApplications: const ['example.app1', 'example.app2'],
        ),
      ),
      networkSettingProvider.overrideWithBuild(
        (_, _) => const NetworkProps(bypassDomain: ['example.org']),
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
        locale: locale,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(body: NetworkListView(renewal: renewal)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  configureAuditFonts();
  setUpAll(() {
    globalState.mihomoVersion = '1.19.30';
  });
  testWidgets('three surfaces, five aligned switches and no DNS shortcut', (
    tester,
  ) async {
    final container = await _mount(tester);
    expect(find.text('VPN 与应用'), findsOneWidget);
    expect(find.text('自动暂停'), findsOneWidget);
    expect(find.text('高级网络设置'), findsOneWidget);
    await captureAudit(tester, 'network-settings');
    expect(find.byType(SurgeListSurface), findsNWidgets(3));
    expect(find.byType(SurgeCard), findsNWidgets(3));
    final switches = find.byType(SurgeSwitch);
    expect(switches, findsNWidgets(5));
    for (var i = 0; i < 5; i++) {
      expect(tester.widget<SurgeSwitch>(switches.at(i)).glass, isTrue);
      expect(
        tester.getCenter(switches.at(i)).dx,
        tester.getCenter(switches.first).dx,
      );
    }
    expect(find.byIcon(SurgeIcons.expand), findsNWidgets(2));
    expect(find.byIcon(SurgeIcons.chevronRight), findsNWidgets(4));
    expect(find.byType(DNSHijackingItem), findsNothing);
    expect(find.text('自动接管'), findsNothing);
    expect(find.textContaining(RegExp(r'\d+ 项')), findsNothing);
    expect(find.text('路由地址').hitTestable(), findsOneWidget);
    final initial = container.read(vpnSettingProvider);
    await tester.tapAt(tester.getCenter(switches.first));
    await tester.tap(find.text('IPv6'));
    await tester.tap(find.byType(AllowBypassItem));
    await tester.pumpAndSettle();
    expect(
      container.read(vpnSettingProvider),
      initial.copyWith(enable: false, ipv6: true, allowBypass: false),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('trusted network edits validate and save the same address', (
    tester,
  ) async {
    final container = await _mount(tester);
    const original = ['192.0.2.0/24', '10。0。0。5'];
    container
        .read(vpnSettingProvider.notifier)
        .update((state) => state.copyWith(smartAutoStopNetworks: original));
    await tester.pumpAndSettle();
    await tester.tap(find.text('可信网络'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();

    Future<void> submit(String value) async {
      await tester.enterText(find.byType(TextFormField), value);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byType(TextFormField), '192。');
    await tester.pump();
    expect(find.textContaining('请输入 IPv4 地址或网段'), findsNothing);
    expect(find.text('192。'), findsOneWidget);
    await submit('192。0。2。0/24');
    expect(find.textContaining('当前已存在'), findsOneWidget);
    await submit(' 198。51．100。8 ');
    expect(find.text('198.51.100.8'), findsOneWidget);
    await tester.tap(find.text('198.51.100.8'));
    await tester.pumpAndSettle();
    await submit('198。51。100。8/33');
    expect(find.textContaining('请输入 IPv4 地址或网段'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('198.51.100.8'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(vpnSettingProvider).smartAutoStopNetworks, [
      ...original,
      '198.51.100.8',
    ]);
    expect(tester.takeException(), isNull);
  });
  testWidgets('smart pause hides conditions while preserving both lists', (
    tester,
  ) async {
    final container = await _mount(tester);
    final initial = container.read(vpnSettingProvider);
    expect(find.text('192.0.2.0/24'), findsOneWidget);
    expect(find.byType(NetworkTriggerPreview), findsOneWidget);
    expect(find.byKey(const ValueKey('example.app1')), findsOneWidget);
    await tester.tap(find.text('智能暂停'));
    await tester.pumpAndSettle();
    expect(find.text('可信网络'), findsNothing);
    expect(find.text('打开这些应用时暂停'), findsNothing);
    expect(find.byType(NetworkTriggerPreview), findsNothing);
    expect(
      container.read(vpnSettingProvider),
      initial.copyWith(smartAutoStop: false),
    );
    await tester.tap(find.text('智能暂停'));
    await tester.pumpAndSettle();
    expect(find.text('可信网络'), findsOneWidget);
    expect(find.text('192.0.2.0/24'), findsOneWidget);
    expect(find.text('打开这些应用时暂停'), findsOneWidget);
    expect(find.byKey(const ValueKey('example.app2')), findsOneWidget);
    expect(container.read(vpnSettingProvider), initial);
    container
        .read(vpnSettingProvider.notifier)
        .update(
          (s) => s.copyWith(
            smartAutoStopApplications: [],
            smartAutoStopNetworks: [],
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('未设置'), findsAtLeastNWidgets(2));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'domains stay private while routes and networks keep real previews',
    (tester) async {
      final container = await _mount(tester);
      final domains = List.generate(17, (i) => 'test-$i.example.org');
      container
          .read(networkSettingProvider.notifier)
          .update((s) => s.copyWith(bypassDomain: domains));
      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(routeAddress: ['198.51.100.0/24']));
      await tester.pumpAndSettle();
      final title = find.text('排除域名');
      final detail = find.text('仅在系统代理启用时生效');
      expect(find.textContaining('example.org'), findsNothing);
      expect(detail, findsNothing);
      expect(tester.getSize(find.byType(BypassDomainItem)).height, 51);
      final arrow = find.byIcon(SurgeIcons.chevronRight);
      expect(
        tester.getCenter(arrow.first).dy,
        closeTo(tester.getCenter(title).dy, 1),
      );
      expect(
        tester.getCenter(arrow.at(1)).dy,
        closeTo(tester.getCenter(find.text('192.0.2.0/24')).dy, 1),
      );
      expect(
        tester.getCenter(arrow.last).dy,
        closeTo(tester.getCenter(find.text('198.51.100.0/24')).dy, 1),
      );
      expect(find.text('17 项'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'system proxy off keeps the bypass editor accessible and preserves updates',
    (tester) async {
      final container = await _mount(tester);
      expect(find.text('example.org'), findsNothing);
      await tester.tap(find.text('系统代理'));
      await tester.pumpAndSettle();
      expect(container.read(vpnSettingProvider).systemProxy, isFalse);
      expect(find.text('仅在系统代理启用时生效'), findsNothing);
      expect(find.text('example.org'), findsNothing);
      await tester.tap(find.text('排除域名'));
      await tester.pumpAndSettle();
      expect(find.byType(ListInputPage), findsOneWidget);
      expect(find.text('example.org'), findsOneWidget);
      globalState.navigatorKey.currentState!.pop(['example.net']);
      await tester.pumpAndSettle();
      expect(container.read(networkSettingProvider).bypassDomain, [
        'example.net',
      ]);
      await tester.tap(find.text('系统代理'));
      await tester.pumpAndSettle();
      expect(find.text('example.net'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'stack and route options keep version limits and CIDR visibility',
    (tester) async {
      final container = await _mount(tester, enabled: false);
      await tester.tap(find.text('VPN 协议栈'));
      await tester.pumpAndSettle();
      expect(find.text('mips'), findsNothing);
      await tester.tap(find.text('gvisor').last);
      await tester.pumpAndSettle();
      expect(
        container.read(patchClashConfigProvider).tun.stack,
        TunStack.gvisor,
      );
      await tester.tap(find.text('路由模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('绕过私有地址'));
      await tester.pumpAndSettle();
      expect(
        container.read(networkSettingProvider).routeMode,
        RouteMode.bypassPrivate,
      );
      expect(find.text('路由地址'), findsNothing);
      await tester.tap(find.text('路由模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('按指定网段'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('路由地址'));
      await tester.pumpAndSettle();
      final page = tester.widget<ListInputPage>(find.byType(ListInputPage));
      expect(page.validator!('invalid'), isNotNull);
      expect(page.validator!('192.0.2.0/24'), isNull);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('narrow dark English page reflows and scrolls', (tester) async {
    await _mount(
      tester,
      width: 320,
      scale: 1.8,
      dark: true,
      locale: const Locale('en'),
    );
    expect(find.text('Pause for selected apps'), findsOneWidget);
    final route = find.byType(RouteAddressItem);
    await tester.scrollUntilVisible(
      route,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Automatic'), findsNothing);
    expect(route.hitTestable(), findsOneWidget);
    await tester.tap(route);
    await tester.pumpAndSettle();
    expect(find.byType(ListInputPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('legacy path retains original smart pause section', (
    tester,
  ) async {
    expect(const NetworkListView().renewal, isFalse);
    await _mount(tester, renewal: false);
    expect(find.byType(SmartAutoStopSection), findsOneWidget);
    expect(find.byType(DNSHijackingItem), findsOneWidget);
    expect(find.text('192.0.2.0/24'), findsOneWidget);
  });
}
