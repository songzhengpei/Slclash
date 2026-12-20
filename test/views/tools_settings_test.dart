import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/advanced.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> mountTools(
  WidgetTester tester, {
  Widget? page,
  bool shortcuts = true,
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
            child: page ?? ToolsView(renewal: renewal),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('groups keep all Android entries above bottom navigation', (
    tester,
  ) async {
    await mountTools(tester);
    expect(find.byType(ToolsShortcuts), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('运行工具')).dx,
      tester.getTopLeft(find.text('网络与内核')).dx,
    );
    expect(
      tester.getTopLeft(find.text('运行工具')).dy -
          tester.getTopLeft(find.byType(ListView)).dy,
      12,
    );

    expect(find.byType(SurgeListSurface), findsNWidgets(2));
    expect(find.text('更多'), findsNothing);
    expect(find.text('开发者模式'), findsNothing);
    expect(find.text('WebDAV / 文件'), findsOneWidget);
    final entries = [
      '运行工具',
      '网络与内核',
      '运行配置',
      '网络',
      'DNS',
      '基本配置',
      '进阶配置',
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
    expect(y, lessThan(803 - SurgeBottomNavLayout.mainPageBottomPaddingFor(0)));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'empty shortcuts collapse; provider changes update labels and developer visibility',
    (tester) async {
      final container = await mountTools(tester, shortcuts: false);
      expect(find.byType(ToolsShortcuts), findsNothing);
      expect(find.text('运行工具'), findsNothing);
      expect(
        tester.getTopLeft(find.text('网络与内核')).dy -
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
      final container = await mountTools(tester);
      await tester.tap(find.text('进阶配置'));
      await tester.pumpAndSettle();
      expect(find.byType(AdvancedConfigView), findsOneWidget);
      globalState.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('英语'));
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, startsWith('en'));
      expect(find.text('英语'), findsOneWidget);
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, startsWith('en'));
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('默认').last);
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'large English labels reflow and last item can scroll above the nav',
    (tester) async {
      await mountTools(
        tester,
        width: 320,
        scale: 1.8,
        dark: true,
        locale: const Locale('en'),
      );
      expect(find.text('Runtime tools'), findsOneWidget);
      expect(find.text('Network & core'), findsOneWidget);
      await tester.fling(find.byType(ListView), const Offset(0, -1400), 2200);
      await tester.pumpAndSettle();
      expect(find.text('App & maintenance'), findsOneWidget);
      expect(find.text('WebDAV / File'), findsOneWidget);
      expect(find.text('About').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('legacy layout is still the default outside Profile', (
    tester,
  ) async {
    expect(const ToolsView().renewal, isFalse);
    await mountTools(tester, renewal: false);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.byType(ToolsShortcuts), findsNothing);
    expect(find.text('运行工具'), findsNothing);
  });
}
