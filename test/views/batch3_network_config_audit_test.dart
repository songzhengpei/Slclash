import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/services/resources/resource_update_plan.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/dns_page.dart';
import 'package:fl_clash/views/config/network_page.dart';
import 'package:fl_clash/views/resources.dart';
import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Package _pkg(String name, String label, int time) => Package(
  packageName: name,
  label: label,
  system: false,
  internet: true,
  lastUpdateTime: time,
);

final _samplePackages = [
  _pkg('com.android.chrome', 'Chrome', 100),
  _pkg('com.tencent.mm', 'WeChat', 200),
  _pkg('com.google.android.youtube', 'YouTube', 300),
];

class _FakeSystemAction extends SystemAction {
  _FakeSystemAction(this._packages);
  final List<Package> _packages;

  @override
  Future<List<Package>> getPackages() async => _packages;
}

Future<ProviderContainer> _mountPage(
  WidgetTester tester,
  Widget page, {
  Locale locale = const Locale('zh', 'CN'),
  List<dynamic> overrides = const [],
}) async {
  const size = Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      packagesProvider.overrideWithBuild((_, _) => _samplePackages),
      systemActionProvider.overrideWith(
        () => _FakeSystemAction(_samplePackages),
      ),
      ...overrides.cast(),
    ],
  );
  globalState.container = container;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    container.dispose();
  });

  final textTheme = buildSlclashTextTheme();
  const spec = StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: locale,
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: textTheme,
          extensions: [
            SurgeTypography.fromTextTheme(textTheme),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: Builder(
          builder: (context) {
            globalState.measure = Measure.of(context, 1);
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState.navigatorKey.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => page),
  );
  await tester.pumpAndSettle();
  return container;
}

List<dynamic> _accessOverrides({required bool enable}) => [
  vpnSettingProvider.overrideWithBuild(
    (_, _) => VpnProps(
      accessControlProps: AccessControlProps(
        enable: enable,
        mode: AccessControlMode.acceptSelected,
      ),
    ),
  ),
];

List<dynamic> _configPageOverrides({
  NetworkProps network = const NetworkProps(),
}) {
  const scope = '1:owner';
  const source = {
    'ipv6': true,
    'dns': {
      'enable': true,
      'enhanced-mode': 'fake-ip',
      'nameserver': ['1.1.1.1'],
      'default-nameserver': ['223.5.5.5'],
    },
  };
  return [
    overrideScopeProvider.overrideWith((_) async => scope),
    currentProfileProvider.overrideWith(
      (_) => const Profile(
        id: 1,
        label: 'Main',
        autoUpdateDuration: Duration.zero,
      ),
    ),
    networkSettingProvider.overrideWithBuild((_, _) => network),
    vpnSettingProvider.overrideWithBuild((_, _) => const VpnProps()),
    patchClashConfigProvider.overrideWithBuild((_, _) => defaultClashConfig),
    configOverridesProvider.overrideWithBuild(
      (_, _) => const ConfigOverrides.empty(),
    ),
    effectiveConfigProvider.overrideWith(
      (ref) async => synthesizeEffectiveConfig(
        source: source,
        scopeKey: scope,
        overrides: ref.watch(configOverridesProvider),
        appendSystemDns: ref.watch(networkSettingProvider).appendSystemDns,
      ),
    ),
    sharedEffectiveConfigProvider.overrideWith(
      (ref) async => synthesizeEffectiveConfig(
        source: source,
        scopeKey: scope,
        overrides: ConfigOverrides(
          global: ref.watch(configOverridesProvider).global,
        ),
      ),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('slclash_batch3_audit_');
    AppPath.useDirectoryForTesting(tempDir);
  });

  tearDownAll(() {
    AppPath.resetForTesting();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('Batch 3 baseline: AccessView, ResourcesView, NetworkPage, SmartPause', () {
    testWidgets('AccessView toggles enable, selects package and persists save', (
      tester,
    ) async {
      final container = await _mountPage(
        tester,
        const AccessView(),
        overrides: _accessOverrides(enable: false),
      );

      await tester.tap(find.byType(SurgeSwitch));
      await tester.pumpAndSettle();
      expect(container.read(accessControlStateProvider).enable, isTrue);

      await tester.tap(find.text('Chrome'));
      await tester.pumpAndSettle();
      expect(
        container.read(accessControlStateProvider).acceptList,
        contains('com.android.chrome'),
      );

      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      final saved = container.read(vpnSettingProvider).accessControlProps;
      expect(saved.enable, isTrue);
      expect(saved.acceptList, contains('com.android.chrome'));
    });

    testWidgets('SmartPauseApplicationsPage search is case-insensitive', (
      tester,
    ) async {
      await _mountPage(
        tester,
        const SmartPauseApplicationsPage(),
        overrides: [
          vpnSettingProvider.overrideWithBuild(
            (_, _) => const VpnProps(smartAutoStop: true),
          ),
        ],
      );

      await tester.tap(find.byIcon(SurgeIcons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'CHROME');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('com.android.chrome')), findsOneWidget);
      expect(find.byKey(const Key('com.tencent.mm')), findsNothing);
    });

    testWidgets('NetworkPage renders localized RouteMode label in zh_CN', (
      tester,
    ) async {
      await _mountPage(
        tester,
        const NetworkPage(),
        locale: const Locale('zh', 'CN'),
        overrides: _configPageOverrides(
          network: const NetworkProps(routeMode: RouteMode.bypassPrivate),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('路由模式'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('routeMode_bypassPrivate'), findsNothing);
      expect(find.text('绕过私有路由地址'), findsOneWidget);
    });

    testWidgets('NetworkPage renders localized RouteMode label in en', (
      tester,
    ) async {
      await _mountPage(
        tester,
        const NetworkPage(),
        locale: const Locale('en'),
        overrides: _configPageOverrides(
          network: const NetworkProps(routeMode: RouteMode.config),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Route mode'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('routeMode_config'), findsNothing);
      expect(find.text('Use config'), findsOneWidget);
    });

    testWidgets('ResourcesView lists 4 Geo items and saves valid edited URL', (
      tester,
    ) async {
      final container = await _mountPage(
        tester,
        const ResourcesView(),
        overrides: [
          patchClashConfigProvider.overrideWithBuild(
            (_, _) => defaultClashConfig,
          ),
        ],
      );

      for (final label in ['GEOIP', 'GEOSITE', 'MMDB', 'ASN']) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(find.byTooltip('编辑').first);
      await tester.pumpAndSettle();
      expect(find.byType(UpdateGeoUrlFormDialog), findsOneWidget);

      const nextUrl = 'https://mirror.example.com/geoip.dat';
      await tester.enterText(find.byType(TextField), nextUrl);
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();

      expect(container.read(patchClashConfigProvider).geoXUrl.geoip, nextUrl);
    });
  });

  group('Batch 3 audit bug reproductions', () {
    testWidgets(
      'STAB-015: AccessView search is case-sensitive and untrimmed',
      (tester) async {
        await _mountPage(
          tester,
          const AccessView(),
          overrides: _accessOverrides(enable: true),
        );

        await tester.tap(find.byIcon(SurgeIcons.search));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'chrome');
        await tester.pumpAndSettle();
        expect(find.text('com.android.chrome'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Chrome');
        await tester.pumpAndSettle();
        expect(find.text('com.android.chrome'), findsNothing);
        expect(find.byType(ApplicationsEmpty), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'chrome ');
        await tester.pumpAndSettle();
        expect(find.text('com.android.chrome'), findsNothing);
        expect(find.byType(ApplicationsEmpty), findsOneWidget);
      },
    );

    testWidgets(
      'STAB-016: AccessView clipboard import retains CR and blank lines',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.getData') {
                return <String, dynamic>{
                  'text': 'com.android.chrome\r\ncom.tencent.mm\r\n',
                };
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final container = await _mountPage(
          tester,
          const AccessView(),
          overrides: _accessOverrides(enable: true),
        );

        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('剪贴板导入'));
        await tester.pumpAndSettle();

        final imported = container.read(accessControlStateProvider).acceptList;
        expect(
          imported,
          containsAll(['com.android.chrome\r', 'com.tencent.mm\r', '']),
        );
        expect(find.text('已保留 3 个未显示的已选应用'), findsOneWidget);
      },
    );

    testWidgets(
      'STAB-017: AccessView Select All FAB mutates list while disabled',
      (tester) async {
        final container = await _mountPage(
          tester,
          const AccessView(),
          overrides: _accessOverrides(enable: false),
        );

        expect(container.read(accessControlStateProvider).enable, isFalse);
        expect(container.read(accessControlStateProvider).acceptList, isEmpty);

        await tester.tap(find.text('全选'));
        await tester.pumpAndSettle();

        expect(container.read(accessControlStateProvider).enable, isFalse);
        expect(
          container.read(accessControlStateProvider).acceptList,
          hasLength(3),
        );
      },
    );

    testWidgets(
      'STAB-018: UpdateGeoUrlFormDialog lacks reset, ignores empty, fails on padded URL',
      (tester) async {
        final container = await _mountPage(
          tester,
          const ResourcesView(),
          overrides: [
            patchClashConfigProvider.overrideWithBuild(
              (_, _) => defaultClashConfig,
            ),
          ],
        );

        await tester.tap(find.byTooltip('编辑').first);
        await tester.pumpAndSettle();
        final dialog = tester.widget<UpdateGeoUrlFormDialog>(
          find.byType(UpdateGeoUrlFormDialog),
        );
        expect(dialog.defaultValue, isNotNull);
        expect(find.text('重置'), findsNothing);
        expect(find.text('恢复默认'), findsNothing);

        await tester.enterText(find.byType(TextField), '');
        await tester.tap(find.text('提交'));
        await tester.pumpAndSettle();
        expect(find.byType(UpdateGeoUrlFormDialog), findsOneWidget);

        await tester.enterText(
          find.byType(TextField),
          ' https://mirror.example.com/geoip.dat ',
        );
        await tester.tap(find.text('提交'));
        await tester.pumpAndSettle();
        expect(find.text('Invalid url'), findsOneWidget);
        expect(
          container.read(patchClashConfigProvider).geoXUrl.geoip,
          defaultClashConfig.geoXUrl.geoip,
        );
      },
    );

    test(
      'STAB-019: Concurrent manual Geo sync throws StateError while busy',
      () async {
        final gate = Completer<String?>();
        final binding = ResourceUpdateBinding(
          plan: ResourceUpdatePlan(
            read: (_) async => null,
            write: (_, _) async => true,
          ),
          update: (_, _) => gate.future,
        );

        final first = binding.manual(() => true, key: 'geoip');
        await Future<void>.delayed(Duration.zero);
        expect(binding.updating.value, contains('geoip'));
        expect(binding.updating.value, isNot(contains('geosite')));

        await expectLater(
          binding.manual(() => true, key: 'geosite'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Resource update in progress',
            ),
          ),
        );

        gate.complete('');
        await first;
      },
    );

    testWidgets(
      'STAB-020: DnsPage renders hardcoded Simplified Chinese in English locale',
      (tester) async {
        await _mountPage(
          tester,
          const DnsPage(),
          locale: const Locale('en'),
          overrides: _configPageOverrides(),
        );

        expect(find.text('Enable profile overrides'), findsOneWidget);
        expect(find.text('追加系统 DNS'), findsOneWidget);
        expect(find.text('启用 DNS'), findsOneWidget);
        expect(find.text('解析模式'), findsOneWidget);
        expect(find.text('默认 DNS'), findsOneWidget);
      },
    );
  });
}
