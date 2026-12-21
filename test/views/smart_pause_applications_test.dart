import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/smart_pause_applications.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _AppSource extends SystemAction {
  _AppSource(this.failFirst);
  final bool failFirst;
  int loads = 0;

  @override
  Future<List<Package>> getPackages() async {
    loads++;
    if (failFirst && loads == 1) throw StateError('Unavailable');
    return [
      for (final name in ['Apple', 'Berry', 'Cherry'])
        Package(
          packageName: 'test.${name.toLowerCase()}',
          label: name,
          system: false,
          internet: true,
          lastUpdateTime: 0,
        ),
    ];
  }
}

Future<ProviderContainer> _renewed(
  WidgetTester tester, {
  bool failFirst = false,
  bool large = false,
}) async {
  await tester.binding.setSurfaceSize(Size(large ? 320 : 384, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [systemActionProvider.overrideWith(() => _AppSource(failFirst))],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final subscription = container.listen(vpnSettingProvider, (_, _) {});
  addTearDown(subscription.close);
  container.read(vpnSettingProvider.notifier).value = const VpnProps(
    smartAutoStop: true,
    smartAutoStopApplications: ['test.cherry', 'test.removed'],
    smartAutoStopNetworks: ['192.0.2.0/24'],
  );
  final textTheme = buildSlclashTextTheme();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: large ? const Locale('en') : const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(
          brightness: large ? Brightness.dark : Brightness.light,
          textTheme: textTheme,
          extensions: [
            large ? SurgeTheme.dark() : SurgeTheme.light(),
            SurgeTypography.fromTextTheme(textTheme),
          ],
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
          child: child!,
        ),
        home: const SmartPauseApplicationsPage(renewal: true),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  const channel = MethodChannel('com.follow.clash/service');
  var permission = false;
  final calls = <String>[];
  setUp(() {
    permission = false;
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'hasUsageAccess' ? permission : true;
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  testWidgets('permission card opens settings and refreshes on resume', (
    tester,
  ) async {
    await _renewed(tester);
    expect(find.byType(SurgeCard), findsOneWidget);
    expect(find.text('未授权'), findsOneWidget);
    expect(find.textContaining('30 秒'), findsOneWidget);
    await tester.tap(find.text('使用情况访问权限'));
    await tester.pumpAndSettle();
    expect(calls, contains('openUsageAccessSettings'));
    permission = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('已授权'), findsOneWidget);
    await tester.tap(find.text('已授权'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c == 'openUsageAccessSettings'), hasLength(2));
  });

  for (final throws in [false, true]) {
    testWidgets('settings launch failure gives manual steps, throws=$throws', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'hasUsageAccess') return permission;
        if (throws) throw PlatformException(code: 'private-error');
        return false;
      });
      await _renewed(tester, large: throws);
      await tester.tap(find.byKey(const Key('usage-access-button')));
      await tester.pumpAndSettle();
      expect(find.byType(SurgeFeedback), findsOneWidget);
      expect(
        find.textContaining(
          throws
              ? 'Could not open settings. In Android Settings, search for Usage access'
              : '系统设置中搜索',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('private-error'), findsNothing);
      expect(find.text(throws ? 'Not granted' : '未授权'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byType(SurgeFeedback), findsNothing);
    });
  }

  testWidgets('selection stays sorted by initial pins and saves removed apps', (
    tester,
  ) async {
    final container = await _renewed(tester);
    expect(find.text('已选 2 个应用'), findsOneWidget);
    final list = find.byType(PackageSelectionList);
    List<String> order() => tester
        .widget<PackageSelectionList>(list)
        .packages
        .map((p) => p.label)
        .toList();
    expect(order(), ['Cherry', 'test.removed', 'Apple', 'Berry']);
    await tester.tap(find.byKey(const Key('test.removed')));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 个应用'), findsOneWidget);
    await tester.tap(find.text('Berry'));
    await tester.pumpAndSettle();
    expect(order(), ['Cherry', 'Apple', 'Berry']);
    expect(container.read(vpnSettingProvider).smartAutoStopApplications, [
      'test.cherry',
      'test.berry',
    ]);
    expect(container.read(vpnSettingProvider).smartAutoStopNetworks, [
      '192.0.2.0/24',
    ]);
    expect(find.text('已选 2 个应用'), findsOneWidget);
  });

  testWidgets(
    'retry, filtering and selection survive large text and keyboard',
    (tester) async {
      await _renewed(tester, large: true, failFirst: true);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Retry loading apps'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(SurgeIcons.search));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.text('Usage access'), findsNothing);
      await tester.enterText(find.byType(TextField), 'TEST.APP');
      await tester.pumpAndSettle();
      expect(find.text('Berry'), findsNothing);
      await tester.tap(find.text('Apple'));
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Cherry');
      await tester.pumpAndSettle();
      expect(find.text('Apple'), findsNothing);
      expect(find.byKey(const Key('test.cherry')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'app-only settings are visible and multi-select leaves networks untouched',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      globalState.container = container;
      final subscription = container.listen(vpnSettingProvider, (_, _) {});
      addTearDown(subscription.close);
      container.read(vpnSettingProvider.notifier).value = const VpnProps(
        smartAutoStop: true,
      );
      container.read(packagesProvider.notifier).value = const [
        Package(
          packageName: 'app.a',
          label: 'App A',
          system: false,
          internet: true,
          lastUpdateTime: 0,
        ),
        Package(
          packageName: 'app.b',
          label: 'App B',
          system: false,
          internet: true,
          lastUpdateTime: 0,
        ),
      ];
      final textTheme = buildSlclashTextTheme();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            theme: ThemeData(
              textTheme: textTheme,
              extensions: [
                SurgeTheme.light(),
                SurgeTypography.fromTextTheme(textTheme),
              ],
            ),
            home: const SmartPauseApplicationsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pause for selected apps'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Usage access')).dx,
        tester
            .getTopLeft(
              find.text(
                'Using a selected app pauses the proxy for the entire device.',
              ),
            )
            .dx,
        reason: 'Permission title and explanation share the page alignment',
      );
      expect(find.text('Authorize'), findsOneWidget);
      expect(
        tester
            .widget<SurgeStatusButton>(
              find.byKey(const Key('usage-access-button')),
            )
            .isActive,
        isFalse,
      );
      expect(find.byType(PackageSelectionList), findsOneWidget);
      expect(find.byType(Divider), findsOneWidget);
      await tester.tap(find.text('App A'));
      await tester.pump();
      await tester.tap(find.text('App B'));
      await tester.pump();
      expect(container.read(vpnSettingProvider).smartAutoStopApplications, [
        'app.a',
        'app.b',
      ]);
      expect(container.read(vpnSettingProvider).smartAutoStopNetworks, isEmpty);
      await tester.tap(find.text('App A'));
      await tester.pump();
      expect(container.read(vpnSettingProvider).smartAutoStopApplications, [
        'app.b',
      ]);
      await tester.tap(find.text('Authorize'));
      await tester.pumpAndSettle();
      expect(calls, contains('openUsageAccessSettings'));
      permission = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Granted'), findsOneWidget);
      final buttonCenter = tester.getCenter(
        find.byKey(const Key('usage-access-button')),
      );
      final labelCenter = tester.getCenter(find.text('Granted'));
      expect(labelCenter.dx, closeTo(buttonCenter.dx, 0.1));
      expect(labelCenter.dy, closeTo(buttonCenter.dy, 0.1));
      expect(
        tester
            .widget<SurgeStatusButton>(
              find.byKey(const Key('usage-access-button')),
            )
            .isActive,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'trigger conditions are nested under total switch in dark theme and large text',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      globalState.container = container;
      final subscription = container.listen(vpnSettingProvider, (_, _) {});
      addTearDown(subscription.close);
      container.read(vpnSettingProvider.notifier).value = const VpnProps(
        smartAutoStop: true,
        smartAutoStopNetworks: ['192.168.100.0/24'],
        smartAutoStopApplications: ['app.a'],
      );
      final textTheme = buildSlclashTextTheme();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            theme: ThemeData(
              brightness: Brightness.dark,
              textTheme: textTheme,
              extensions: [
                SurgeTheme.dark(),
                SurgeTypography.fromTextTheme(textTheme),
              ],
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const Scaffold(body: SmartAutoStopSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final section = find.byKey(const Key('smart-pause-section'));
      expect(
        find.descendant(of: section, matching: find.text('Trigger conditions')),
        findsNothing,
      );
      expect(
        find.descendant(of: section, matching: find.text('Trusted Networks')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text('Pause for selected apps'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Smart Pause'));
      await tester.pumpAndSettle();
      expect(find.text('Trigger conditions'), findsNothing);
      expect(find.text('Trusted Networks'), findsNothing);
      expect(find.text('Pause for selected apps'), findsNothing);
      expect(container.read(vpnSettingProvider).smartAutoStopNetworks, [
        '192.168.100.0/24',
      ]);
      expect(container.read(vpnSettingProvider).smartAutoStopApplications, [
        'app.a',
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
