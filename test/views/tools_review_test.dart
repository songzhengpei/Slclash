import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/views/logs.dart';
import 'package:fl_clash/views/theme.dart';
import 'package:fl_clash/views/tool_detail.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/update_failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'audit_screenshots.dart';
import 'restore_scope_test.dart' show archive;

const _original = DAVProps(
  uri: 'https://sample.invalid/dav/',
  user: 'sample-account',
  password: 'example-only',
  fileName: 'private-folder/Example.zip',
);

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  StaticThemeSpec spec = StaticThemeSpec.grayBlackLight,
  bool compact = false,
  bool english = false,
  bool bound = false,
  bool followSystem = false,
}) async {
  final size = Size(compact ? 320 : 384, 803);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  if (bound) container.read(davSettingProvider.notifier).value = _original;
  container.read(themeSettingProvider.notifier).value = defaultThemeProps
      .copyWith(
        themeMode: followSystem
            ? ThemeMode.system
            : spec.brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
        pureBlack: true,
        primaryColor: spec.preset == StaticThemePreset.grayBlack
            ? legacyGraySeedColor
            : defaultPrimaryColor,
      );
  final text = buildSlclashTextTheme();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final prefs = ref.watch(themeSettingProvider);
          ThemeData theme(Brightness brightness) {
            final preset = StaticThemeSpec.resolve(
              prefs.primaryColor == legacyGraySeedColor
                  ? StaticThemePreset.grayBlack
                  : StaticThemePreset.blueWhite,
              brightness,
            );
            final scheme = prefs.dynamicColor
                ? ref
                      .watch(genColorSchemeProvider(brightness))
                      .toPureBlack(
                        brightness == Brightness.dark && prefs.pureBlack,
                      )
                : preset.colorScheme;
            return ThemeData(
              colorScheme: scheme,
              textTheme: text,
              extensions: [
                SurgeTypography.fromTextTheme(text),
                prefs.dynamicColor
                    ? SurgeTheme.fromColorScheme(scheme)
                    : SurgeTheme.fromColors(
                        preset.colors,
                        stateColors: preset.stateColors,
                      ),
              ],
            );
          }

          return MaterialApp(
            navigatorKey: globalState.navigatorKey,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            locale: english ? const Locale('en') : const Locale('zh', 'CN'),
            themeMode: prefs.themeMode,
            theme: theme(Brightness.light),
            darkTheme: theme(Brightness.dark),
            builder: (context, content) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(compact ? 1.3 : 1)),
              child: content!,
            ),
            home: child,
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  configureAuditFonts();
  setUpAll(() {
    globalState.packageInfo = PackageInfo(
      appName: 'SlClash',
      packageName: 'org.example',
      version: '1.0.0',
      buildNumber: '1',
    );
    globalState.accentColor = const Color(0xFF3C7D59);
    globalState.corePalette = null;
  });
  testWidgets(
    'T05 raw export and clear require separate consent for hidden history',
    (tester) async {
      await _mount(
        tester,
        const LogsView(),
        spec: StaticThemeSpec.blueWhiteDark,
      );
      final logs = globalState.container.read(logsProvider.notifier);
      logs.value = FixedList<Log>(
        100,
        list: [
          const Log(dateTime: '11:00:00', payload: 'fixture one'),
          const Log(dateTime: '11:00:00', payload: 'fixture two'),
        ],
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final labels = AppLocalizations.current;
      Future<void> more() async {
        await tester.tap(find.byTooltip(labels.more).first);
        await tester.pumpAndSettle();
      }

      await more();
      await _tap(tester, labels.exportLogs);
      await _tap(tester, '导出原始日志');
      expect(find.textContaining('可能含网址', findRichText: true), findsWidgets);
      await captureAudit(tester, 'raw-logs');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(logs.value.length, 2);
      await more();
      await _tap(tester, '清空日志');
      expect(find.textContaining('筛选隐藏', findRichText: true), findsWidgets);
      await _tap(tester, labels.cancel);
      expect(logs.value.length, 2);
      await more();
      await _tap(tester, '清空日志');
      await _tap(tester, '清空');
      expect(logs.value.length, 0);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  for (final english in [false, true]) {
    testWidgets(
      'T12 follow brightness, dynamic fallback, pure black and manual light en=$english',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(App().methodChannel, (call) async {
              expect(call.method, 'getLauncherIcon');
              return 'default';
            });
        final platform = tester.binding.platformDispatcher;
        platform.platformBrightnessTestValue = Brightness.light;
        addTearDown(platform.clearPlatformBrightnessTestValue);
        await _mount(
          tester,
          const ThemeView(renewal: true),
          english: english,
          compact: english,
          followSystem: true,
        );
        final labels = AppLocalizations.current;
        ColorScheme colors() =>
            Theme.of(tester.element(find.byType(ThemeView))).colorScheme;
        expect(colors().brightness, Brightness.light);
        await _tap(tester, labels.dynamicColor);
        expect(
          globalState.container.read(themeSettingProvider).dynamicColor,
          isTrue,
        );
        // The launcher icon also uses the English label Original.
        final original = find.text(english ? 'Original' : '原色').first;
        await tester.ensureVisible(original);
        await tester.pumpAndSettle();
        await tester.tap(original);
        await tester.pumpAndSettle();
        expect(
          globalState.container.read(themeSettingProvider).schemeVariant,
          DynamicSchemeVariant.content,
        );
        expect(
          colors().primary,
          ColorScheme.fromSeed(
            seedColor: globalState.accentColor,
            dynamicSchemeVariant: DynamicSchemeVariant.content,
          ).primary,
        );
        final tag = english ? 'en-320' : 'zh-384';
        await captureAudit(tester, 'dynamic-light-$tag');
        platform.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
        expect(colors().brightness, Brightness.dark);
        expect(colors().surface, Colors.black);
        await captureAudit(tester, 'dynamic-black-$tag');
        await _tap(tester, labels.light);
        expect(colors().brightness, Brightness.light);
        await _tap(tester, english ? 'System' : '跟随系统');
        expect(colors().brightness, Brightness.dark);
        await _tap(tester, labels.dynamicColor);
        expect(
          colors().surface,
          StaticThemeSpec.grayBlackDark.colorScheme.surface,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final spec in StaticThemeSpec.values) {
    final tag = '${spec.preset.name}-${spec.brightness.name}';
    testWidgets(
      'T15 failed check, T16 reset back keeps bound credentials $tag',
      (tester) async {
        await _mount(
          tester,
          BackupAndRestore(
            renewal: true,
            connectionCheck: () async => throw StateError('private-failure'),
          ),
          spec: spec,
          compact: spec.brightness == Brightness.dark,
          bound: true,
        );
        expect(find.text('无法连接'), findsOneWidget);
        expect(find.textContaining('private-'), findsNothing);
        expect(find.textContaining('sample.invalid'), findsNothing);
        expect(find.textContaining(_original.password), findsNothing);
        await captureAudit(tester, 'backup-$tag');
        final prefs = globalState.container.read(appSettingProvider);
        await _tap(tester, '清除本机数据');
        expect(
          find.textContaining('外部备份和远端文件不受影响', findRichText: true),
          findsWidgets,
        );
        await captureAudit(tester, 'reset-$tag');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(globalState.container.read(davSettingProvider), _original);
        expect(globalState.container.read(appSettingProvider), prefs);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('T15 old account cannot save or remove a newer binding', (
    tester,
  ) async {
    await _mount(
      tester,
      BackupAndRestore(renewal: true, connectionCheck: () async => false),
      bound: true,
    );
    await _tap(tester, '编辑');
    final dav = globalState.container.read(davSettingProvider.notifier);
    final newer = _original.copyWith(user: 'replacement');
    dav.value = newer;
    await tester.pumpAndSettle();
    await _tap(tester, '保存');
    expect(find.textContaining('未执行此操作', findRichText: true), findsWidgets);
    await captureAudit(tester, 'stale-account');
    expect(globalState.container.read(davSettingProvider), newer);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    if (find.text('移除 WebDAV 设置').evaluate().isNotEmpty) {
      await _tap(tester, '移除 WebDAV 设置');
      await _tap(tester, '删除');
    } else {
      await _tap(tester, '删除');
    }
    expect(find.textContaining('未执行此操作', findRichText: true), findsWidgets);
    expect(globalState.container.read(davSettingProvider), newer);
    expect(tester.takeException(), isNull);
  });
  for (final replace in [false, true]) {
    testWidgets(
      'T14 history preview hides paths and back is not consent replace=$replace',
      (tester) async {
        await _mount(
          tester,
          const BackupAndRestore(renewal: true),
          compact: replace,
          spec: replace
              ? StaticThemeSpec.blueWhiteDark
              : StaticThemeSpec.grayBlackLight,
        );
        final prepared = await UnifiedBackupService.inspect(
          archive(policies: true, settings: true),
        );
        final labels = AppLocalizations.current;
        final result = confirmBackupAction(
          tester.element(find.byType(BackupAndRestore)),
          strategy: replace
              ? RestoreStrategy.override
              : RestoreStrategy.compatible,
          fileName: 'private-location/History.zip',
          title: labels.restore,
          confirmLabel: labels.restore,
          message: restoreScopeText(prepared, replace: replace, zh: true),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('History.zip', findRichText: true),
          findsWidgets,
        );
        expect(
          find.textContaining('private-location', findRichText: true),
          findsNothing,
        );
        expect(
          find.textContaining(replace ? '替换本机脚本' : '合并脚本', findRichText: true),
          findsWidgets,
        );
        await captureAudit(
          tester,
          replace ? 'restore-replace' : 'restore-merge',
        );
        if (replace) {
          await tester.binding.handlePopRoute();
        } else {
          await _tap(tester, labels.cancel);
        }
        await tester.pumpAndSettle();
        expect(await result, isFalse);
      },
    );
  }
  for (final beta in [false, true]) {
    testWidgets(
      'T17 same and cross-channel check failures, back, retry, releases beta=$beta',
      (tester) async {
        final actions = <bool>[];
        await _mount(
          tester,
          Scaffold(
            body: SafeArea(
              child: Builder(
                builder: (context) => ToolDetailList(
                  children: [
                    ToolDetailGroup(
                      children: aboutUpdateRows(
                        context,
                        enabled: true,
                        beta: beta,
                        onCheck: actions.add,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          compact: beta,
          spec: beta
              ? StaticThemeSpec.blueWhiteDark
              : StaticThemeSpec.grayBlackLight,
        );
        final title = AppLocalizations.current.checkUpdate;
        await _tap(tester, title);
        await _tap(tester, beta ? '检查正式版' : '检查 Beta 版');
        expect(actions, [false, true]);
        for (final cross in actions) {
          final target = beta != cross;
          for (final choice in ['返回', '重试', '查看发布页']) {
            final result = confirmUpdateCheckRetry(
              title: title,
              beta: target,
              zh: true,
              status: cross ? UpdateStatus.manual : UpdateStatus.failed,
            );
            await tester.pumpAndSettle();
            expect(
              find.text('$title · ${target ? 'Beta 版' : '正式版'}'),
              findsOneWidget,
            );
            expect(
              find.textContaining(
                cross ? '已暂停应用内下载' : '无法核实官方版本',
                findRichText: true,
              ),
              findsWidgets,
            );
            if (choice == '返回') {
              await captureAudit(
                tester,
                'check-${target ? 'beta' : 'stable'}-${cross ? 'manual' : 'failed'}',
              );
              await tester.binding.handlePopRoute();
            } else {
              await _tap(tester, choice);
            }
            await tester.pumpAndSettle();
            expect(await result, choice == '返回' ? null : choice == '重试');
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
