import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/advanced.dart';
import 'package:fl_clash/views/config/config.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:fl_clash/views/config/scripts.dart';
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
  bool blue = false,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 803);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWithBuild((_, _) => const []),
      scriptsProvider.overrideWithBuild((_, _) => Stream.value([])),
      globalRulesProvider.overrideWithBuild((_, _) => Stream.value([])),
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
                  builder: (_) => Scaffold(body: Text('opened ${label.name}')),
                ),
          ],
        ),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = blue
      ? dark
            ? StaticThemeSpec.blueWhiteDark
            : StaticThemeSpec.blueWhiteLight
      : dark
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

Finder resultNamed(String text) =>
    find.descendant(of: find.byType(ListView), matching: find.text(text));

Future<void> searchTools(WidgetTester tester, String query) async {
  if (find.byType(TextField).evaluate().isEmpty) {
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.byType(TextField), query);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('groups keep all Android entries above bottom navigation', (
    tester,
  ) async {
    await mountTools(tester);
    expect(find.byType(ToolsShortcuts), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('运行工具')).dx,
      tester.getTopLeft(find.text('内核与覆写')).dx,
    );
    expect(
      tester.getTopLeft(find.text('运行工具')).dy -
          tester.getTopLeft(find.byType(ListView)).dy,
      12,
    );

    expect(find.byType(SurgeListSurface), findsNWidgets(3));
    expect(
      tester.getCenter(find.text('运行差异')).dy,
      tester.getCenter(find.text('运行配置')).dy,
    );
    expect(find.text('更多'), findsNothing);
    expect(find.text('开发者模式'), findsNothing);
    expect(find.text('WebDAV / 文件'), findsOneWidget);
    final entries = [
      '运行工具',
      '内核与覆写',
      '运行配置',
      '基本配置',
      'DNS',
      '进阶配置',
      'Android 网络',
      '网络',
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
        tester.getTopLeft(find.text('内核与覆写')).dy -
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
      expect(find.text('Core & overrides'), findsOneWidget);
      await tester.fling(find.byType(ListView), const Offset(0, -1400), 2200);
      await tester.pumpAndSettle();
      expect(find.text('App & maintenance'), findsOneWidget);
      expect(find.text('WebDAV / File'), findsOneWidget);
      expect(find.text('About').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('runtime filters open directly and return to tools', (
    tester,
  ) async {
    await mountTools(tester);
    await tester.tap(find.text('运行差异'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RuntimeView>(find.byType(RuntimeView)).initialFilter,
      RuntimeFilter.differences,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('运行配置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'search opens runtime fields and filter targets and keeps the query on return',
    (tester) async {
      final container = await mountTools(tester);
      final settings = container.read(appSettingProvider);
      await searchTools(tester, '  DNS.IPV6 ');
      expect(find.text('DNS IPv6'), findsOneWidget);
      expect(find.text('开启'), findsNothing);
      await tester.tap(find.text('dns.ipv6'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RuntimeView>(find.byType(RuntimeView)).initialQuery,
        'dns.ipv6',
      );
      expect(find.textContaining('请先在配置页添加或选择订阅'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('DNS IPv6'), findsOneWidget);
      await searchTools(tester, '混合端口');
      expect(find.text('mixed-port'), findsOneWidget);
      for (final (text, filter) in [
        ('已存覆写', RuntimeFilter.overrides),
        ('订阅已提供', RuntimeFilter.supplied),
        ('默认与补全', RuntimeFilter.additions),
      ]) {
        await searchTools(tester, text);
        await tester.tap(resultNamed(text));
        await tester.pumpAndSettle();
        expect(
          tester.widget<RuntimeView>(find.byType(RuntimeView)).initialFilter,
          filter,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('退出'));
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider), settings);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search routes shortcuts and settings without exposing hidden tools',
    (tester) async {
      await mountTools(tester);
      await searchTools(tester, '开发者');
      expect(find.text('没有匹配的工具或字段'), findsOneWidget);
      await searchTools(tester, '请求');
      await tester.tap(resultNamed('请求'));
      await tester.pumpAndSettle();
      expect(find.text('opened requests'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '脚本');
      await tester.tap(resultNamed('脚本'));
      await tester.pumpAndSettle();
      expect(find.byType(ScriptsView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '规则');
      await tester.tap(resultNamed('附加规则'));
      await tester.pumpAndSettle();
      expect(find.byType(AddedRulesView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('进阶配置').first);
      await tester.pumpAndSettle();
      expect(find.byType(AdvancedConfigView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await searchTools(tester, '智能暂停');
      expect(find.text('网络'), findsOneWidget);
      expect(find.text('基本配置'), findsNothing);
      await tester.tap(find.byTooltip('取消'));
      await tester.pumpAndSettle();
      expect(find.text('运行工具'), findsOneWidget);
      await tester.tap(find.byTooltip('退出'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('T01 tasks use existing pages and return with the query intact', (
    tester,
  ) async {
    final container = await mountTools(tester);
    final original = container.read(configProvider);
    for (final (query, result, page) in [
      ('自动端口', '基本配置', ConfigView),
      ('AAAA', 'DNS', DnsListView),
      ('默认出站', '出站与规则', RuntimeView),
      ('通配地址', '端口与监听', RuntimeView),
      ('建立回执', '接管状态', RuntimeView),
      ('我的修改', '已存覆写', RuntimeView),
      ('YAML', '全部字段', RuntimeView),
      ('上一版', '运行差异', RuntimeView),
    ]) {
      await searchTools(tester, query);
      await tester.tap(resultNamed(result));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      if (page == RuntimeView) {
        final view = tester.widget<RuntimeView>(find.byType(page));
        expect(view.initialFields, query == 'YAML');
        expect(view.initialFilter, switch (query) {
          '上一版' => RuntimeFilter.differences,
          '我的修改' => RuntimeFilter.overrides,
          _ => RuntimeFilter.all,
        });
        expect(find.textContaining('请先在配置页添加或选择订阅'), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(resultNamed(result), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        query,
      );
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byTooltip('退出'));
    await tester.pumpAndSettle();
    expect(container.read(configProvider), original);
  });

  testWidgets(
    'T01 public protocol templates and YAML aliases never index dynamic keys',
    (tester) async {
      await mountTools(tester);
      for (final (query, result, path) in [
        ('VLESS uuid', 'VLESS · 节点', 'proxies'),
        ('监听器 hy2', 'HYSTERIA2 · 监听器', 'listeners'),
        ('WG', 'WIREGUARD · 节点', 'proxies'),
        ('proxy-groups.url-test', 'URL-TEST · 代理组', 'proxy-groups'),
        ('proxies/*/uuid', 'proxies.*.uuid', 'proxies'),
        ('DNS/IPV6', 'dns.ipv6', 'dns.ipv6'),
      ]) {
        await searchTools(tester, query);
        await tester.tap(resultNamed(result));
        await tester.pumpAndSettle();
        expect(
          tester.widget<RuntimeView>(find.byType(RuntimeView)).initialQuery,
          path,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(resultNamed(result), findsOneWidget);
      }
      await searchTools(tester, 'VLESS');
      expect(resultNamed('VLESS · 节点'), findsOneWidget);
      expect(resultNamed('VLESS · 监听器'), findsOneWidget);
      for (final query in [
        'proxies.SYNTHETIC_PRIVATE.uuid',
        'private.example.invalid',
        'hy2 SYNTHETIC_PRIVATE',
      ]) {
        await searchTools(tester, query);
        expect(find.text('没有匹配的工具或字段'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final blue in [false, true]) {
    for (final dark in [false, true]) {
      testWidgets(
        '320 dp at 180% keeps tools usable with keyboard, blue=$blue dark=$dark',
        (tester) async {
          await mountTools(
            tester,
            width: 320,
            scale: 1.8,
            blue: blue,
            dark: dark,
          );
          expect(
            tester.getCenter(find.text('运行差异')).dy,
            greaterThan(tester.getCenter(find.text('运行配置')).dy),
          );
          await tester.fling(
            find.byType(ListView),
            const Offset(0, -1400),
            2200,
          );
          await tester.pumpAndSettle();
          expect(find.text('关于').hitTestable(), findsOneWidget);
          await searchTools(tester, 'DNS IPv6');
          tester.view.viewInsets = const FakeViewPadding(bottom: 320);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          expect(resultNamed('dns.ipv6').hitTestable(), findsOneWidget);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('退出'));
          await tester.pumpAndSettle();
          expect(find.text('关于').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'language picker shows supported fallback without rewriting a saved variant on cancel',
    (tester) async {
      final container = await mountTools(
        tester,
        locale: const Locale('en'),
        dark: true,
        blue: true,
      );
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(locale: 'zh_TW'));
      await tester.pumpAndSettle();
      expect(find.text('Simplified Chinese'), findsOneWidget);
      await tester.ensureVisible(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.text('English').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(appSettingProvider).locale, 'zh_TW');
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(locale: 'fr_FR'));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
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
