import '../views/basic_fixture.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/views/config/general.dart'
    show TestUrlItem, validPortSet;
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/application_setting.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/config.dart';
import 'package:fl_clash/views/config/advanced.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  Widget page = const ConfigView(renewal: true),
  PatchClashConfig patch = const PatchClashConfig(),
  bool dark = false,
  bool selected = true,
  bool accept = true,
  bool ready = true,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (selected) {
    const config = Config(currentProfileId: 1, themeProps: ThemeProps());
    const input = RuntimeInput(null, {}, '1/sample');
    final base = <String, dynamic>{
      'hosts': patch.hosts,
      'global-ua': patch.globalUa,
    };
    settingsRuntimeRecord.value = SettingsRuntimeRecord(
      config,
      '',
      profileOwner: 'sample',
      document: RuntimeDocument(input, base, base, {}, false, true),
    );
    addTearDown(() => settingsRuntimeRecord.value = null);
  }
  final container = ProviderContainer(
    overrides: [
      if (ready)
        ...basicFixture(
          accept: accept,
          base: {'global-ua': patch.globalUa, 'hosts': patch.hosts},
        ),
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      appSettingProvider.overrideWithBuild(
        (_, _) => const AppSettingProps(
          testUrl:
              'https://login:private1@resolver.example.org:8443/private2?key=private3#private4',
        ),
      ),
      currentProfileIdProvider.overrideWithBuild((_, _) => selected ? 1 : null),
      patchClashConfigProvider.overrideWithBuild((_, _) => patch),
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
            child: page,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _open(WidgetTester tester, String name) async {
  final finder = find.text(name).first;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('decimal ports, disabled values and bounds', () {
    expect(validPortSet(['07890', '0', '0', '1024', '49151']), isTrue);
    expect(validPortSet(['07890', '7890', '0', '0', '0']), isFalse);
    for (final value in ['80', '49152', '0x2020', '']) {
      expect(validPortSet(['7890', '0', '0', '0', value]), isFalse);
    }
    expect(validPortSet(['0', '0', '0', '0', '0']), isFalse);
  });
  testWidgets('missing subscription cannot create a global edit', (
    tester,
  ) async {
    final c = await _mount(tester, selected: false);
    await _open(tester, '端口');
    expect(find.byType(TextFormField), findsNothing);
    await _open(tester, '内核 IPv6');
    expect(c.read(runtimeOverridesProvider), isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });
  testWidgets('port edits cannot cross a source change under the same id', (
    tester,
  ) async {
    final c = await _mount(tester);
    await _open(tester, '端口');
    await tester.enterText(find.byType(TextFormField).first, '8200');
    settingsRuntimeRecord.value = const SettingsRuntimeRecord(
      Config(currentProfileId: 1, themeProps: ThemeProps()),
      '',
      profileOwner: 'changed',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(c.read(runtimeOverridesProvider), isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });
  testWidgets('collapsed advanced fields still block an invalid save', (
    tester,
  ) async {
    final c = await _mount(tester);
    await _open(tester, '端口');
    await tester.tap(find.byType(CommonExpandIcon));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), '');
    await tester.tap(find.byType(CommonExpandIcon));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(5));
    expect(c.read(runtimeOverridesProvider), isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Android core settings retain all entries after draft confirmation',
    (tester) async {
      final c = await _mount(tester);
      expect(find.byType(SurgeListSurface), findsNWidgets(3));
      expect(find.byType(SurgeSwitch), findsNWidgets(8));
      expect(find.byIcon(SurgeIcons.chevronRight), findsNWidgets(3));
      expect(find.byIcon(SurgeIcons.expand), findsNWidgets(2));
      expect(find.textContaining('127.0.0.1:9090'), findsOneWidget);
      final original = c.read(effectivePatchProvider);
      final vpn = c.read(vpnSettingProvider);
      final network = c.read(networkSettingProvider);
      for (final label in [
        '局域网代理',
        '外部控制器',
        '内核 IPv6',
        '追加系统 DNS',
        '统一延迟',
        'TCP 并发',
        '查找进程',
        '地理数据低内存模式',
      ]) {
        await _open(tester, label);
      }
      final current = c.read(effectivePatchProvider);
      expect(current.allowLan, !original.allowLan);
      expect(current.externalController, isNot(original.externalController));
      expect(current.ipv6, !original.ipv6);
      expect(current.unifiedDelay, !original.unifiedDelay);
      expect(current.tcpConcurrent, !original.tcpConcurrent);
      expect(current.findProcessMode, isNot(original.findProcessMode));
      expect(current.geodataLoader, isNot(original.geodataLoader));
      expect(c.read(vpnSettingProvider), vpn);
      expect(
        c.read(networkSettingProvider).appendSystemDns,
        !network.appendSystemDns,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'standalone latency URL hides credentials until explicit editing',
    (tester) async {
      final c = await _mount(tester, page: const Scaffold(body: TestUrlItem()));
      expect(find.text('https://resolver.example.org:8443'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      await tester.tap(find.text('https://resolver.example.org:8443'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<InputDialog>(find.byType(InputDialog)).value,
        c.read(appSettingProvider).testUrl,
      );
    },
  );

  testWidgets('URL and custom UA are redacted outside the original editors', (
    tester,
  ) async {
    final c = await _mount(
      tester,
      patch: const PatchClashConfig(
        hosts: {'example.org': '192.0.2.1'},
        globalUa: 'private-agent',
      ),
    );
    expect(find.text('https://resolver.example.org:8443'), findsOneWidget);
    expect(find.text('example.org → 192.0.2.1'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    await _open(tester, '测速链接');
    final dialog = tester.widget<InputDialog>(find.byType(InputDialog));
    expect(dialog.value, c.read(appSettingProvider).testUrl);
    expect(dialog.validator!('invalid'), isNotNull);
    await tester.enterText(
      find.byType(TextFormField),
      'https://example.net/ping',
    );
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(c.read(appSettingProvider).testUrl, 'https://example.net/ping');
    expect(find.text('https://example.net'), findsOneWidget);
    await _open(tester, '域名映射（Hosts）');
    expect(find.byType(MapInputPage), findsOneWidget);
    globalState.navigatorKey.currentState!.pop({'host.example': '192.0.2.2'});
    await tester.pumpAndSettle();
    expect(c.read(effectivePatchProvider).hosts, {'host.example': '192.0.2.2'});
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'port dialog rejects invalid and duplicate values then saves all ports',
    (tester) async {
      final c = await _mount(tester);
      await _open(tester, '端口');
      final ports = find.byType(TextFormField);
      await tester.enterText(ports.first, '80');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(c.read(effectivePatchProvider).mixedPort, 7890);
      await tester.enterText(ports.first, '8100');
      await tester.tap(find.byType(CommonExpandIcon));
      await tester.pumpAndSettle();
      expect(ports, findsNWidgets(5));
      await tester.enterText(ports.at(1), '8100');
      await tester.pumpAndSettle();
      expect(find.text('请输入不同的端口'), findsWidgets);
      await tester.enterText(ports.at(1), '8101');
      await tester.ensureVisible(find.text('提交'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(c.read(effectivePatchProvider).mixedPort, 8100);
      expect(c.read(effectivePatchProvider).port, 8101);
      expect(find.text('预计使用 8100'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('UA and log option menus still commit their values', (
    tester,
  ) async {
    final c = await _mount(tester);
    await _open(tester, '日志等级');
    await tester.tap(find.text('warning').last);
    await tester.pumpAndSettle();
    expect(c.read(effectivePatchProvider).logLevel, LogLevel.warning);
    await _open(tester, '请求标识（UA）');
    await tester.tap(find.text('clash-verge/v2.4.2'));
    await tester.pumpAndSettle();
    expect(c.read(effectivePatchProvider).globalUa, 'clash-verge/v2.4.2');
    expect(find.text('clash-verge/v2.4.2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('advanced settings point to the three original pages', (
    tester,
  ) async {
    await _mount(tester, page: const AdvancedConfigView(renewal: true));
    expect(find.byType(SurgeListSurface), findsOneWidget);
    expect(find.byIcon(SurgeIcons.chevronRight), findsNWidgets(3));
    final pages = tester
        .widgetList<ListItem>(find.byType(ListItem))
        .map((tile) => (tile.delegate as OpenDelegate).widget.runtimeType);
    expect(pages, [AccessView, AddedRulesView, ScriptsView]);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'two Android application groups retain seven independent settings',
    (tester) async {
      final c = await _mount(
        tester,
        page: const ApplicationSettingView(renewal: true),
      );
      expect(find.byType(SurgeListSurface), findsNWidgets(2));
      final original = c.read(appSettingProvider);
      final switches = find.byType(SurgeSwitch);
      expect(switches, findsNWidgets(7));
      for (var i = 0; i < 7; i++) {
        expect(tester.widget<SurgeSwitch>(switches.at(i)).glass, isTrue);
        await tester.tapAt(tester.getCenter(switches.at(i)));
        await tester.pumpAndSettle();
      }
      expect(
        c.read(appSettingProvider),
        original.copyWith(
          minimizeOnExit: !original.minimizeOnExit,
          autoRun: !original.autoRun,
          hidden: !original.hidden,
          isAnimateToPage: !original.isAnimateToPage,
          closeConnections: !original.closeConnections,
          onlyStatisticsProxy: !original.onlyStatisticsProxy,
          autoCheckUpdate: !original.autoCheckUpdate,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
  for (final page in const [
    ConfigView(renewal: true),
    AdvancedConfigView(renewal: true),
    ApplicationSettingView(renewal: true),
  ]) {
    testWidgets('narrow English dark layout reflows for ${page.runtimeType}', (
      tester,
    ) async {
      await _mount(
        tester,
        page: page,
        width: 320,
        scale: 1.8,
        dark: true,
        locale: const Locale('en'),
      );
      await tester.fling(find.byType(ListView), const Offset(0, -1800), 2200);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('debug keeps the original layout by default', (tester) async {
    expect(const ConfigView().renewal, isFalse);
    expect(const AdvancedConfigView().renewal, isFalse);
    expect(const ApplicationSettingView().renewal, isFalse);
    await _mount(tester, page: const ConfigView());
    expect(find.byType(SurgeListSurface), findsNothing);
    expect(find.text('IPv6'), findsOneWidget);
  });
}
