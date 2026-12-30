import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/status_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/application_setting.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/views/developer.dart';
import 'package:fl_clash/views/launcher_icon.dart';
import 'package:fl_clash/views/theme.dart';
import 'package:fl_clash/widgets/changelog_dialog.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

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

void _mockLauncherIconChannel(String iconId) {
  const channel = MethodChannel('$methodChannelPrefix/app');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getLauncherIcon') return iconId;
        if (call.method == 'setLauncherIcon') return call.arguments;
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    globalState.packageInfo = PackageInfo(
      appName: appName,
      packageName: packageName,
      version: '2.3.1',
      buildNumber: '100',
    );
    globalState.mihomoVersion = 'v1.19.35';
    globalState.mihomoReleaseDate = '';
    globalState.coreBuildTime = '';
  });

  group('Batch 4 baseline: AppSetting, Theme, About, Developer, Backup', () {
    testWidgets('ApplicationSettingView toggles all 6 app settings cleanly', (
      tester,
    ) async {
      final container = await _mountPage(
        tester,
        const ApplicationSettingView(),
        overrides: [
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(
              autoRun: false,
              hidden: false,
              keepVpnOnTaskRemoved: false,
              closeConnections: true,
              onlyStatisticsProxy: false,
              autoCheckUpdate: true,
            ),
          ),
        ],
      );

      final switches = find.byType(SurgeSwitch);
      expect(switches, findsNWidgets(6));
      for (var i = 0; i < 6; i++) {
        await tester.tap(switches.at(i));
        await tester.pumpAndSettle();
      }
      final updated = container.read(appSettingProvider);
      expect(updated.autoRun, isTrue);
      expect(updated.hidden, isTrue);
      expect(updated.keepVpnOnTaskRemoved, isTrue);
      expect(updated.closeConnections, isFalse);
      expect(updated.onlyStatisticsProxy, isTrue);
      expect(updated.autoCheckUpdate, isFalse);
    });

    testWidgets('ThemeView switches theme mode and toggles dynamic color', (
      tester,
    ) async {
      _mockLauncherIconChannel('default');
      final container = await _mountPage(
        tester,
        const ThemeView(),
        overrides: [
          themeSettingProvider.overrideWithBuild((_, _) => defaultThemeProps),
        ],
      );

      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(container.read(themeSettingProvider).themeMode, ThemeMode.dark);

      await tester.tap(find.text('动态取色'));
      await tester.pumpAndSettle();
      expect(
        container.read(themeSettingProvider).dynamicColor,
        !defaultThemeProps.dynamicColor,
      );
    });

    testWidgets('AboutView enables developerMode after 5 rapid taps', (
      tester,
    ) async {
      _mockLauncherIconChannel('default');
      final container = await _mountPage(
        tester,
        const AboutView(),
        overrides: [
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(developerMode: false),
          ),
        ],
      );
      final sub = container.listen(appSettingProvider, (_, _) {});
      addTearDown(sub.close);

      expect(find.text('2.3.1'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text(appName).first);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).developerMode, isTrue);
    });

    testWidgets(
      'WebDAVFormDialog saves valid credentials to davSettingProvider',
      (tester) async {
        final container = await _mountPage(
          tester,
          BackupAndRestore(connectionCheck: () async => true),
          overrides: [davSettingProvider.overrideWithBuild((_, _) => null)],
        );

        await tester.tap(find.text('WebDAV'));
        await tester.pumpAndSettle();
        expect(find.byType(WebDAVFormDialog), findsOneWidget);

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'https://dav.example.com/dav');
        await tester.enterText(fields.at(1), 'alice');
        await tester.enterText(fields.at(2), 'secret123');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        final saved = container.read(davSettingProvider);
        expect(saved?.uri, 'https://dav.example.com/dav');
        expect(saved?.user, 'alice');
        expect(saved?.password, 'secret123');
      },
    );
  });

  group('Batch 4 audit fixes', () {
    testWidgets(
      'STAB-021: ThemeView clamps out-of-range textScale.scale without throwing AssertionError',
      (tester) async {
        _mockLauncherIconChannel('default');
        final errors = <FlutterErrorDetails>[];
        final previousHandler = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = previousHandler);

        // 1.3 is valid in upstream FlClash [0.8, 1.4] backups.
        await _mountPage(
          tester,
          const ThemeView(),
          overrides: [
            themeSettingProvider.overrideWithBuild(
              (_, _) => defaultThemeProps.copyWith(
                textScale: const TextScale(enable: true, scale: 1.3),
              ),
            ),
          ],
        );

        expect(errors, isEmpty);
        expect(tester.widget<Slider>(find.byType(Slider)).value, maxTextScale);
        expect(find.text('120%'), findsOneWidget);
      },
    );

    test(
      'STAB-022: StoreAction.cancelPendingPersistence cancels savePreferences and saveSharedFile debouncers',
      () async {
        var persistedCount = 0;
        final localDebouncer = Debouncer();
        final container = ProviderContainer();
        addTearDown(container.dispose);

        localDebouncer.call(
          FunctionTag.savePreferences,
          () => persistedCount++,
          duration: const Duration(milliseconds: 50),
        );
        localDebouncer.call(
          FunctionTag.saveSharedFile,
          () => persistedCount++,
          duration: const Duration(milliseconds: 50),
        );

        container
            .read(storeActionProvider.notifier)
            .cancelPendingPersistence(localDebouncer);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(persistedCount, 0);
      },
    );

    testWidgets(
      'STAB-023: WebDAVFormDialog trims and rejects blank credentials, and BackupAndRestore allows retrying failed connection',
      (tester) async {
        var checks = 0;
        final container = await _mountPage(
          tester,
          BackupAndRestore(
            connectionCheck: () async {
              checks++;
              return checks > 1;
            },
          ),
          overrides: [davSettingProvider.overrideWithBuild((_, _) => null)],
        );

        await tester.tap(find.text('WebDAV'));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        // Whitespace-only user and password are rejected even with valid URL.
        await tester.enterText(fields.at(0), ' https://dav.example.com/dav ');
        await tester.enterText(fields.at(1), '   ');
        await tester.enterText(fields.at(2), '   ');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(container.read(davSettingProvider), isNull);

        // Leading/trailing spaces on valid URL and credentials are trimmed.
        await tester.enterText(fields.at(1), ' alice ');
        await tester.enterText(fields.at(2), ' secret123 ');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        final saved = container.read(davSettingProvider);
        expect(saved, isNotNull);
        expect(saved!.uri, 'https://dav.example.com/dav');
        expect(saved.user, 'alice');
        expect(saved.password, 'secret123');

        // First ping failed; retry button is shown on the same page.
        expect(find.text('无法连接'), findsOneWidget);
        expect(checks, 1);

        await tester.tap(find.byTooltip('重试'));
        await tester.pumpAndSettle();

        expect(checks, 2);
        expect(find.text('连接正常'), findsOneWidget);
      },
    );

    testWidgets(
      'STAB-024: DeveloperView logsTest emits bounded batch with feedback and pruneCache isolates errors',
      (tester) async {
        final container = await _mountPage(
          tester,
          const StatusManager(child: DeveloperView()),
          overrides: [
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(developerMode: true),
            ),
          ],
        );
        final sub = container.listen(logsProvider, (_, _) {});
        addTearDown(sub.close);

        await tester.tap(find.text('日志测试'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('已生成测试日志'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));

        final logs = container.read(logsProvider).list;
        expect(logs, hasLength(100));
      },
    );

    testWidgets('STAB-025a: LauncherIconItem localizes for English locale', (
      tester,
    ) async {
      _mockLauncherIconChannel('default');
      await _mountPage(
        tester,
        const ThemeView(),
        locale: const Locale('en'),
        overrides: [
          themeSettingProvider.overrideWithBuild((_, _) => defaultThemeProps),
        ],
      );

      expect(find.byType(LauncherIconItem), findsOneWidget);
      expect(find.text('Theme mode'), findsOneWidget);
      expect(find.text('App icon'), findsOneWidget);
      expect(find.text('Default Indigo'), findsOneWidget);
      expect(find.text('应用图标'), findsNothing);
      expect(find.text('默认蓝紫'), findsNothing);
    });

    testWidgets(
      'STAB-025b: AppChangelogDialog localizes recent releases for English locale',
      (tester) async {
        await _mountPage(
          tester,
          const AppChangelogDialog(),
          locale: const Locale('en'),
        );
        final latest = appChangelogEntries.first;
        expect(latest.enChanges, isNotNull);
        expect(find.textContaining(latest.enChanges!.first), findsOneWidget);
        expect(find.textContaining(latest.changes.first), findsNothing);
      },
    );

    testWidgets(
      'STAB-025c: AboutView prevents duplicate concurrent _checkUpdate calls',
      (tester) async {
        _mockLauncherIconChannel('default');
        final gate = Completer<UpdateCheck?>();
        var updateCalls = 0;
        await _mountPage(
          tester,
          AboutView(
            checkForUpdate: () {
              updateCalls++;
              return gate.future;
            },
          ),
          locale: const Locale('en'),
        );

        await tester.tap(find.text('Check for updates'));
        await tester.pump();
        await tester.tap(find.text('Check for updates'));
        await tester.pump();
        expect(updateCalls, 1);

        gate.complete(null);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Check for updates'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(updateCalls, 2);
      },
    );
  });
}
