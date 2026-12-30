import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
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
      systemActionProvider.overrideWith(() => _FakeSystemAction(_samplePackages)),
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

Future<void> _tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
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

List<dynamic> _resourceOverrides() => [
  patchClashConfigProvider.overrideWithBuild((_, _) => defaultClashConfig),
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
      (_) => const Profile(id: 1, label: 'Main', autoUpdateDuration: Duration.zero),
    ),
    networkSettingProvider.overrideWithBuild((_, _) => network),
    vpnSettingProvider.overrideWithBuild((_, _) => const VpnProps()),
    patchClashConfigProvider.overrideWithBuild((_, _) => defaultClashConfig),
    configOverridesProvider.overrideWithBuild((_, _) => const ConfigOverrides.empty()),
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
        overrides: ConfigOverrides(global: ref.watch(configOverridesProvider).global),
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
    testWidgets('AccessView toggles enable, selects package and persists save', (tester) async {
      final container = await _mountPage(
        tester,
        const AccessView(),
        overrides: _accessOverrides(enable: false),
      );
      await _tapAndSettle(tester, find.byType(SurgeSwitch));
      expect(container.read(accessControlStateProvider).enable, isTrue);
      await _tapAndSettle(tester, find.text('Chrome'));
      expect(container.read(accessControlStateProvider).acceptList, contains('com.android.chrome'));
      await _tapAndSettle(tester, find.byTooltip('保存'));
      final saved = container.read(vpnSettingProvider).accessControlProps;
      expect(saved.enable, isTrue);
      expect(saved.acceptList, contains('com.android.chrome'));
    });

    testWidgets('SmartPauseApplicationsPage search is case-insensitive', (tester) async {
      await _mountPage(
        tester,
        const SmartPauseApplicationsPage(),
        overrides: [vpnSettingProvider.overrideWithBuild((_, _) => const VpnProps(smartAutoStop: true))],
      );
      await _tapAndSettle(tester, find.byIcon(SurgeIcons.search));
      await tester.enterText(find.byType(TextField), 'CHROME');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('com.android.chrome')), findsOneWidget);
      expect(find.byKey(const Key('com.tencent.mm')), findsNothing);
    });

    testWidgets('NetworkPage renders localized RouteMode label in zh_CN', (tester) async {
      await _mountPage(
        tester,
        const NetworkPage(),
        locale: const Locale('zh', 'CN'),
        overrides: _configPageOverrides(network: const NetworkProps(routeMode: RouteMode.bypassPrivate)),
      );
      await tester.scrollUntilVisible(find.text('路由模式'), 250, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('routeMode_bypassPrivate'), findsNothing);
      expect(find.text('绕过私有路由地址'), findsOneWidget);
    });

    testWidgets('NetworkPage renders localized RouteMode label in en', (tester) async {
      await _mountPage(
        tester,
        const NetworkPage(),
        locale: const Locale('en'),
        overrides: _configPageOverrides(network: const NetworkProps(routeMode: RouteMode.config)),
      );
      await tester.scrollUntilVisible(find.text('Route mode'), 250, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('routeMode_config'), findsNothing);
      expect(find.text('Use config'), findsOneWidget);
    });

    testWidgets('ResourcesView lists 4 Geo items, shows auto-update summary, and saves valid edited URL', (tester) async {
      final binding = ResourceUpdateBinding(
        plan: ResourceUpdatePlan(read: (_) async => null, write: (_, _) async => true),
        update: (_, _) async => '',
      );
      final container = await _mountPage(tester, ResourcesView(updates: binding), overrides: _resourceOverrides());
      expect(find.text('自动更新'), findsOneWidget);
      expect(find.text('七日'), findsOneWidget);
      for (final label in ['GEOIP', 'GEOSITE', 'MMDB', 'ASN']) {
        expect(find.text(label), findsOneWidget);
      }
      await _tapAndSettle(tester, find.byTooltip('编辑').first);
      expect(find.byType(UpdateGeoUrlFormDialog), findsOneWidget);
      const nextUrl = 'https://mirror.example.com/geoip.dat';
      await tester.enterText(find.byType(TextField), nextUrl);
      await _tapAndSettle(tester, find.text('提交'));
      expect(container.read(patchClashConfigProvider).geoXUrl.geoip, nextUrl);
    });
  });

  group('Batch 3 audit fixes', () {
    testWidgets('STAB-015: AccessView search is case-insensitive and trimmed', (tester) async {
      await _mountPage(tester, const AccessView(), overrides: _accessOverrides(enable: true));
      await _tapAndSettle(tester, find.byIcon(SurgeIcons.search));
      for (final query in ['chrome', 'Chrome', 'chrome ', '  CHROME  ']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pumpAndSettle();
        expect(find.text('com.android.chrome'), findsOneWidget);
        expect(find.text('com.tencent.mm'), findsNothing);
      }
      await tester.enterText(find.byType(TextField), '  wechat ');
      await tester.pumpAndSettle();
      expect(find.text('com.tencent.mm'), findsOneWidget);
    });

    testWidgets(
      'STAB-016: AccessView clipboard import cleans CR/whitespace/blanks and export awaits with feedback',
      (tester) async {
        String? exportedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': 'com.android.chrome\r\n  com.tencent.mm  \r\n\r\ninvalid line\r\n'};
            }
            if (call.method == 'Clipboard.setData') {
              exportedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final container = await _mountPage(
          tester,
          const StatusManager(child: AccessView()),
          overrides: _accessOverrides(enable: true),
        );
        await _tapAndSettle(tester, find.byTooltip('更多'));
        await _tapAndSettle(tester, find.text('剪贴板导入'));
        expect(container.read(accessControlStateProvider).acceptList, ['com.android.chrome', 'com.tencent.mm']);
        expect(find.textContaining('未显示的已选应用'), findsNothing);

        await _tapAndSettle(tester, find.byTooltip('保存'));
        await _tapAndSettle(tester, find.byTooltip('更多'));
        await tester.tap(find.text('导出剪贴板'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(exportedText, 'com.android.chrome\ncom.tencent.mm');
        expect(find.text('复制成功'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
      },
    );

    testWidgets('STAB-017: AccessView hides Select All FAB while disabled', (tester) async {
      final container = await _mountPage(tester, const AccessView(), overrides: _accessOverrides(enable: false));
      expect(container.read(accessControlStateProvider).enable, isFalse);
      expect(container.read(accessControlStateProvider).acceptList, isEmpty);
      expect(find.text('全选'), findsNothing);

      await _tapAndSettle(tester, find.byType(SurgeSwitch));
      expect(find.text('全选'), findsOneWidget);
      await _tapAndSettle(tester, find.text('全选'));
      expect(container.read(accessControlStateProvider).acceptList, hasLength(3));
    });

    testWidgets('STAB-018: UpdateGeoUrlFormDialog provides reset, validates empty, and trims URL', (tester) async {
      final container = await _mountPage(tester, const ResourcesView(), overrides: _resourceOverrides());
      await _tapAndSettle(tester, find.byTooltip('编辑').first);
      final dialog = tester.widget<UpdateGeoUrlFormDialog>(find.byType(UpdateGeoUrlFormDialog));
      expect(dialog.defaultValue, isNotNull);
      expect(find.byTooltip('重置'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await _tapAndSettle(tester, find.text('提交'));
      expect(find.byType(UpdateGeoUrlFormDialog), findsOneWidget);
      expect(find.textContaining('不能为空'), findsOneWidget);

      await tester.enterText(find.byType(TextField), ' https://mirror.example.com/geoip.dat ');
      await _tapAndSettle(tester, find.text('提交'));
      expect(find.byType(UpdateGeoUrlFormDialog), findsNothing);
      expect(container.read(patchClashConfigProvider).geoXUrl.geoip, 'https://mirror.example.com/geoip.dat');

      await _tapAndSettle(tester, find.byTooltip('编辑').first);
      await _tapAndSettle(tester, find.byTooltip('重置'));
      await _tapAndSettle(tester, find.text('提交'));
      expect(container.read(patchClashConfigProvider).geoXUrl.geoip, defaultClashConfig.geoXUrl.geoip);
    });

    testWidgets('STAB-019: ResourcesView disables all sync buttons and top-bar sync while updating', (tester) async {
      final gate = Completer<String?>();
      var calls = 0;
      final binding = ResourceUpdateBinding(
        plan: ResourceUpdatePlan(read: (_) async => null, write: (_, _) async => true),
        update: (_, _) {
          calls++;
          return gate.future;
        },
      );
      await _mountPage(tester, ResourcesView(updates: binding), overrides: _resourceOverrides());
      final syncButtons = find.byTooltip('同步');
      expect(syncButtons, findsNWidgets(5)); // 1 top-bar + 4 rows

      await tester.tap(syncButtons.at(1));
      await tester.pump();
      expect(calls, 1);

      // Tapping top-bar sync or another row sync while busy must be ignored.
      await tester.tap(syncButtons.at(0));
      await tester.tap(syncButtons.at(2));
      await tester.pump();
      expect(calls, 1);
      expect(tester.takeException(), isNull);

      gate.complete('');
      await tester.pumpAndSettle();
      await _tapAndSettle(tester, syncButtons.at(2));
      expect(calls, 2);
    });

    testWidgets('STAB-020: DnsPage and config dialogs render localized English labels in English locale', (tester) async {
      await _mountPage(tester, const DnsPage(), locale: const Locale('en'), overrides: _configPageOverrides());
      for (final en in [
        'Device enhancement',
        'Profile DNS settings',
        'Current profile · Main',
        'Append system DNS',
        'Enable DNS',
        'DNS mode',
        'Default nameservers',
        'Fallback nameservers',
        'Bootstrap DNS',
      ]) {
        expect(find.text(en), findsOneWidget);
      }
      for (final zh in ['追加系统 DNS', '启用 DNS', '解析模式', '默认 DNS']) {
        expect(find.text(zh), findsNothing);
      }

      await _tapAndSettle(tester, find.byTooltip('Edit profile settings'));
      await _tapAndSettle(tester, find.text('Default nameservers'));
      expect(find.text('Add address'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      await _tapAndSettle(tester, find.text('Cancel'));

      await tester.scrollUntilVisible(find.text('Nameserver policy'), 250, scrollable: find.byType(Scrollable).first);
      await _tapAndSettle(tester, find.text('Nameserver policy'));
      expect(find.byTooltip('Add rule'), findsOneWidget);
    });

    testWidgets(
      'ISSUE-53: ResourcesView displays active profile effective geox-url and resets manual override cleanly',
      (tester) async {
        const subGeoipUrl = 'https://sub.example.com/geoip.dat';
        const customGeoipUrl = 'https://custom.example.com/geoip.dat';
        final container = await _mountPage(
          tester,
          const ResourcesView(),
          overrides: [
            patchClashConfigProvider.overrideWithBuild(
              (_, _) => defaultClashConfig,
            ),
            effectiveConfigProvider.overrideWith(
              (ref) async => synthesizeEffectiveConfig(
                source: const {
                  'geox-url': {'geoip': subGeoipUrl},
                },
                patch: ref.watch(patchClashConfigProvider),
              ),
            ),
          ],
        );

        // Resource list hides raw domains per ui-guidelines; effective URL appears in edit dialog.
        expect(find.text(subGeoipUrl), findsNothing);

        await _tapAndSettle(tester, find.byTooltip('编辑').first);
        final initialDialog = tester.widget<UpdateGeoUrlFormDialog>(
          find.byType(UpdateGeoUrlFormDialog),
        );
        expect(initialDialog.url, subGeoipUrl);
        expect(initialDialog.defaultValue, subGeoipUrl);

        await tester.enterText(find.byType(TextField), customGeoipUrl);
        await _tapAndSettle(tester, find.text('提交'));
        expect(
          container.read(patchClashConfigProvider).geoXUrl.geoip,
          customGeoipUrl,
        );
        expect(find.text(customGeoipUrl), findsNothing);

        await _tapAndSettle(tester, find.byTooltip('编辑').first);
        final customDialog = tester.widget<UpdateGeoUrlFormDialog>(
          find.byType(UpdateGeoUrlFormDialog),
        );
        expect(customDialog.url, customGeoipUrl);
        await _tapAndSettle(tester, find.byTooltip('重置'));
        await _tapAndSettle(tester, find.text('提交'));
        expect(
          container.read(patchClashConfigProvider).geoXUrl.geoip,
          defaultClashConfig.geoXUrl.geoip,
        );
        await _tapAndSettle(tester, find.byTooltip('编辑').first);
        final resetDialog = tester.widget<UpdateGeoUrlFormDialog>(
          find.byType(UpdateGeoUrlFormDialog),
        );
        expect(resetDialog.url, subGeoipUrl);
      },
    );

    testWidgets(
      'ISSUE-53: ResourcesView manual update distinguishes up-to-date vs updated file',
      (tester) async {
        final geoipFile = File('${tempDir.path}/$GEOIP');
        geoipFile.writeAsBytesSync([1, 2, 3]);
        addTearDown(() {
          if (geoipFile.existsSync()) geoipFile.deleteSync();
        });

        var modifyFile = false;
        final binding = ResourceUpdateBinding(
          plan: ResourceUpdatePlan(
            read: (_) async => null,
            write: (_, _) async => true,
          ),
          update: (_, _) async {
            if (modifyFile) {
              geoipFile.writeAsBytesSync([1, 2, 3, 4, 5, 6]);
            }
            return '';
          },
        );
        await _mountPage(
          tester,
          StatusManager(child: ResourcesView(updates: binding)),
          overrides: _resourceOverrides(),
        );

        final geoipSyncButton = find.descendant(
          of: find.ancestor(
            of: find.text('GEOIP'),
            matching: find.byType(ResourceDataRow),
          ),
          matching: find.byTooltip('同步'),
        );
        await tester.tap(geoipSyncButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('GEOIP 已是最新'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));

        modifyFile = true;
        await tester.tap(geoipSyncButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('GEOIP 已更新'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
      },
    );
  });
}
