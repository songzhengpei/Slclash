import 'dart:async';

import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/common/common.dart' show Measure;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class ApplyRecorder extends SettingsApply {
  final notifications = <int>[];

  @override
  SettingsApplyStatus build() =>
      const SettingsApplyStatus(SettingsApplyPhase.idle);

  @override
  void savedEdit(int profileId, Future<void> Function() rollback) {
    notifications.add(profileId);
  }
}

Future<ProviderContainer> mountToolsHome(
  WidgetTester tester, {
  bool shortcuts = true,
  ApplyRecorder? recorder,
  Stream<List<Rule>>? activeRules,
  bool dark = false,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
  ConfigOverrides edits = const ConfigOverrides.empty(),
  String? scope = '9:owner',
  VoidCallback? onPreview,
  Map<String, dynamic> source = const {},
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      if (recorder != null) settingsApplyProvider.overrideWith(() => recorder),
      if (activeRules != null) ...[
        currentProfileIdProvider.overrideWithBuild((_, _) => 9),
        addedRulesStreamProvider(9).overrideWith((_) => activeRules),
      ],
      profilesStreamProvider.overrideWith(
        (_) => Stream.value(
          scope == null
              ? const []
              : const [
                  Profile(
                    id: 9,
                    label: '日常线路',
                    autoUpdateDuration: Duration.zero,
                  ),
                ],
        ),
      ),
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
      globalRulesProvider.overrideWithBuild((_, _) => Stream.value([])),
      scriptsProvider.overrideWithBuild((_, _) => Stream.value([])),
      clashConfigProvider(9).overrideWith((_) async => const ClashConfig()),
      profileAddedRulesProvider(
        9,
      ).overrideWithBuild((_, _) => Stream.value([])),
      profileDisabledRuleIdsProvider(
        9,
      ).overrideWithBuild((_, _) => Stream.value([])),
      profileProvider(
        9,
      ).overrideWith((ref) => ref.watch(currentProfileProvider)),
      currentProfileProvider.overrideWith(
        (_) => scope == null
            ? null
            : const Profile(
                id: 9,
                label: '日常线路',
                autoUpdateDuration: Duration.zero,
              ),
      ),
      overrideScopeProvider.overrideWith((_) async => scope),
      configOverridesProvider.overrideWithBuild((_, _) => edits),
      effectiveConfigProvider.overrideWith((_) async {
        onPreview?.call();
        return synthesizeEffectiveConfig(
          source: source,
          scopeKey: scope,
          overrides: edits,
        );
      }),
      sharedEffectiveConfigProvider.overrideWith((_) async {
        onPreview?.call();
        return null;
      }),
      moreToolsSelectorStateProvider.overrideWithValue(
        MoreToolsSelectorState(
          navigationItems: [
            if (shortcuts)
              for (final label in [
                PageLabel.requests,
                PageLabel.connections,
                PageLabel.resources,
                PageLabel.logs,
              ])
                NavigationItem(
                  label: label,
                  icon: const Icon(Icons.list),
                  builder: (_) => const SizedBox(),
                ),
          ],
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
            child: const ToolsView(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState.measure = Measure.of(
    tester.element(find.byType(ToolsView)),
    scale,
  );
  return container;
}

void main() {
  test('inactive script bindings also prevent shared script deletion', () {
    const other = Profile(
      id: 10,
      autoUpdateDuration: Duration.zero,
      scriptId: 8,
    );
    expect(scriptIsReferenced([other], 8), isTrue);
    expect(scriptIsReferenced([other], 9), isFalse);
  });

  for (final edit in [false, true]) {
    testWidgets('only changed merged rules trigger apply, edit=$edit', (
      tester,
    ) async {
      final recorder = ApplyRecorder();
      final rules = StreamController<List<Rule>>();
      addTearDown(rules.close);
      final container = await mountToolsHome(
        tester,
        recorder: recorder,
        activeRules: rules.stream,
      );
      await tester.tap(find.text('订阅覆写'));
      await tester.pumpAndSettle();
      rules.add([]);
      await tester.pumpAndSettle();
      expect(find.byType(ScriptsView), findsOneWidget);
      expect(find.byType(AddedRulesView, skipOffstage: false), findsNWidgets(2));
      expect(find.text('立即应用'), findsNothing);
      expect(
        container.read(currentProfileProvider)?.overwriteType,
        OverwriteType.standard,
      );
      rules.add([
        if (edit)
          const Rule(id: 1, ruleAction: RuleAction.MATCH, ruleTarget: 'DIRECT'),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('立即应用'), edit ? findsOneWidget : findsNothing);
      Navigator.pop(tester.element(find.byType(OverwriteView)));
      await tester.pumpAndSettle();
      expect(recorder.notifications, edit ? [9] : isEmpty);
    });
  }

  testWidgets('group order and alignment persist above bottom navigation', (
    tester,
  ) async {
    await mountToolsHome(tester);
    expect(find.byType(ToolsShortcuts), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('活动与日志')).dx,
      tester.getTopLeft(find.text('网络与连接')).dx,
    );
    expect(
      tester.getTopLeft(find.text('活动与日志')).dy -
          tester.getTopLeft(find.byType(ListView)).dy,
      12,
    );

    expect(find.byType(SurgeListSurface), findsNWidgets(3));
    expect(find.text('配置管理'), findsNothing);
    expect(find.text('我的修改与 YAML'), findsNothing);
    expect(find.text('更多'), findsNothing);
    expect(find.text('访问控制'), findsNothing);
    expect(find.text('订阅覆写与脚本'), findsNothing);
    expect(find.text('开发者选项'), findsNothing);
    expect(find.text('WebDAV · 本地'), findsOneWidget);
    final entries = [
      '活动与日志',
      '网络与连接',
      '网络与 VPN',
      'DNS',
      '端口与局域网',
      '分应用代理',
      '代理与分流',
      '流量与规则',
      '订阅覆写',
      '高级设置',
      '应用与维护',
      '应用程序',
      '主题',
      '语言',
      '备份与恢复',
      '关于',
    ];
    double y = 0;
    for (final title in entries) {
      final row = find.text(title);
      expect(row, findsOneWidget);
      final rect = tester.getRect(row);
      expect(rect.top, greaterThan(y));
      y = rect.bottom;
    }
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('关于')).dy,
      lessThan(803 - SurgeBottomNavLayout.mainPageBottomPaddingFor(0)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'empty shortcuts collapse; provider changes update labels and developer visibility',
    (tester) async {
      final container = await mountToolsHome(tester, shortcuts: false);
      expect(find.byType(ToolsShortcuts), findsNothing);
      expect(find.text('活动与日志'), findsNothing);
      expect(
        tester.getTopLeft(find.text('网络与连接')).dy -
            tester.getTopLeft(find.byType(ListView)).dy,
        8,
      );
      expect(find.text('跟随系统'), findsWidgets);
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) => state.copyWith(locale: 'zh_CN', developerMode: true),
          );
      container
          .read(themeSettingProvider.notifier)
          .update((state) => state.copyWith(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();
      expect(find.text('简体中文'), findsOneWidget);
      expect(find.text('开发者选项'), findsOneWidget);
      expect(find.text('深色模式 · 色彩 · 图标'), findsOneWidget);
      expect(
        tester.getCenter(find.text('开发者选项')).dy,
        lessThan(tester.getCenter(find.text('关于')).dy),
      );
      expect(find.byIcon(SurgeIcons.expand), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'settings continue to open the existing destination and locale picker',
    (tester) async {
      final container = await mountToolsHome(tester);
      await tester.tap(find.text('订阅覆写'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<OverwriteView>(find.byType(OverwriteView)).profileId,
        9,
      );
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('英语'));
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, startsWith('en'));
      expect(find.text('English'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'large English labels reflow and last item can scroll above the nav',
    (tester) async {
      await mountToolsHome(
        tester,
        width: 320,
        scale: 1.8,
        dark: true,
        locale: const Locale('en'),
      );
      expect(find.text('Activity & logs'), findsOneWidget);
      expect(find.text('Network & connections'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('About'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('App & maintenance'), findsOneWidget);
      expect(find.text('WebDAV · Local'), findsOneWidget);
      expect(find.text('About').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('shared libraries remain available without a profile', (
    tester,
  ) async {
    await mountToolsHome(tester, scope: null);
    await tester.tap(find.text('订阅覆写'));
    await tester.pumpAndSettle();
    expect(find.byType(ScriptsView), findsOneWidget);
    expect(find.text('覆写脚本库'), findsOneWidget);
    expect(find.text('全局附加规则'), findsOneWidget);
    expect(find.byType(AddedRulesView), findsOneWidget);
    expect(find.text('本订阅附加规则'), findsNothing);
    expect(find.text('自定义'), findsNothing);
    expect(find.text('启用脚本'), findsNothing);
    expect(find.byIcon(SurgeIcons.add), findsNWidgets(2));
  });

  testWidgets('language picker dismissal preserves the current locale', (
    tester,
  ) async {
    final container = await mountToolsHome(tester, shortcuts: false);
    container
        .read(appSettingProvider.notifier)
        .update((s) => s.copyWith(locale: 'zh_CN'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('语言'));
    await tester.tap(find.text('语言'));
    await tester.pumpAndSettle();
    expect(find.byType(Radio<String>), findsNWidgets(3));
    expect(find.text('zh-CN'), findsNothing);
    globalState.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).locale, 'zh_CN');
    await tester.tap(find.text('语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Radio<String>).first);
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).locale, isNull);
  });
}
