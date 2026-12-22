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
import 'package:fl_clash/views/config/advanced.dart';
import 'package:fl_clash/views/config/network_editors.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> mountToolsHome(
  WidgetTester tester, {
  bool shortcuts = true,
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
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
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
      networkFenceReaderProvider.overrideWithValue(() async => null),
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
  return container;
}

void main() {
  testWidgets('group order and alignment persist above bottom navigation', (
    tester,
  ) async {
    await mountToolsHome(tester);
    expect(find.byType(ToolsShortcuts), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('运行工具')).dx,
      tester.getTopLeft(find.text('网络连接')).dx,
    );
    expect(
      tester.getTopLeft(find.text('运行工具')).dy -
          tester.getTopLeft(find.byType(ListView)).dy,
      12,
    );

    expect(find.byType(SurgeListSurface), findsNWidgets(3));
    expect(find.text('配置管理'), findsNothing);
    expect(find.text('我的修改与 YAML'), findsNothing);
    expect(find.text('更多'), findsNothing);
    expect(find.text('开发者模式'), findsNothing);
    expect(find.text('WebDAV / 文件'), findsOneWidget);
    final entries = [
      '运行工具',
      '网络连接',
      '网络与 VPN',
      'DNS',
      '端口与局域网',
      '应用范围',
      '代理与分流',
      '订阅覆写与脚本',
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
      expect(find.text('运行工具'), findsNothing);
      expect(
        tester.getTopLeft(find.text('网络连接')).dy -
            tester.getTopLeft(find.byType(ListView)).dy,
        8,
      );
      expect(find.text('默认'), findsOneWidget);
      container
          .read(appSettingProvider.notifier)
          .update(
            (state) => state.copyWith(locale: 'zh_CN', developerMode: true),
          );
      container
          .read(themeSettingProvider.notifier)
          .update((state) => state.copyWith(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();
      expect(find.text('中文简体'), findsOneWidget);
      expect(find.text('开发者模式'), findsOneWidget);
      expect(find.text('深色'), findsOneWidget);
      expect(
        tester.getCenter(find.text('开发者模式')).dy,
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
      await tester.tap(find.text('订阅覆写与脚本'));
      await tester.pumpAndSettle();
      expect(find.byType(AdvancedConfigView), findsOneWidget);
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('英语'));
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, startsWith('en'));
      expect(find.text('英语'), findsOneWidget);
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
      expect(find.text('Runtime tools'), findsOneWidget);
      expect(find.text('Network connections'), findsOneWidget);
      await tester.fling(find.byType(ListView), const Offset(0, -1400), 2200);
      await tester.pumpAndSettle();
      expect(find.text('App & maintenance'), findsOneWidget);
      expect(find.text('WebDAV / File'), findsOneWidget);
      expect(find.text('About').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('language picker dismissal preserves the current locale', (
    tester,
  ) async {
    final container = await mountToolsHome(tester, shortcuts: false);
    container
        .read(appSettingProvider.notifier)
        .update((s) => s.copyWith(locale: 'zh_CN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('语言'));
    await tester.pumpAndSettle();
    globalState.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).locale, 'zh_CN');
  });
}
