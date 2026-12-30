import 'dart:convert';

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/agent/mcp_controller.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/mcp_settings.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  bool compact = false,
  McpSettings settings = const McpSettings(),
  List<String> ips = const ['192.168.10.111'],
  Locale locale = const Locale('zh', 'CN'),
  bool failLoad = false,
}) async {
  final size = Size(compact ? 320 : 384, 800);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  var saved = jsonEncode(settings);
  final container = ProviderContainer(
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => size),
      mcpSettingsStoreProvider.overrideWithValue(
        McpSettingsStore(
          read: (_) async {
            if (failLoad) throw const FormatException('corrupt');
            return saved;
          },
          write: (_, value) async {
            saved = value;
            return true;
          },
        ),
      ),
      mcpAddressesProvider.overrideWithValue(() async => ips),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = compact
      ? StaticThemeSpec.grayBlackDark
      : StaticThemeSpec.grayBlackLight;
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
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(compact ? 1.6 : 1)),
          child: child!,
        ),
        home: const McpSettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'MCP keeps independent switches and token controls without footers',
    (tester) async {
      final container = await _mount(tester);
      McpSettings settings() => container.read(mcpControllerProvider).settings;
      expect(find.text('MCP 服务'), findsOneWidget);
      expect(find.text('未开启'), findsOneWidget);
      expect(find.byType(SurgeSwitch), findsNWidgets(2));
      expect(find.byType(Switch), findsNothing);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.ancestor(
                of: find.text('接入桌面端'),
                matching: find.byType(AnimatedOpacity),
              ),
            )
            .opacity,
        lessThan(1),
      );
      expect(
        find.bySemanticsLabel(RegExp('127\\.0\\.0\\.1:17899/mcp')),
        findsOneWidget,
      );
      expect(find.textContaining('13 个工具 · 4 个诊断模板'), findsNothing);
      await _tap(tester, '允许局域网访问');
      expect(settings().allowLan, true);
      expect(settings().enabled, false);
      expect(find.text('192.168.10.111'), findsOneWidget);
      expect(find.textContaining('可远程操控代理与修改配置，且应用重启后不会自动开启'), findsNothing);
      await _tap(tester, '访问密钥');
      await _tap(tester, '生成随机密钥');
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        true,
      );
      await _tap(tester, '保存');
      final token = settings().bearerToken;
      expect(token, hasLength(32));
      expect(find.text(token), findsNothing);
      expect(find.text('包含访问密钥，请勿分享'), findsNothing);
      expect(find.text('••••••'), findsOneWidget);
      expect(find.textContaining('当前局域网免密访问'), findsNothing);
      await _tap(tester, '访问密钥');
      await _tap(tester, '清空');
      await _tap(tester, '取消');
      expect(settings().bearerToken, token);
      await _tap(tester, '访问密钥');
      await _tap(tester, '清空');
      await _tap(tester, '保存');
      expect(settings().bearerToken, isEmpty);
      expect(find.textContaining('当前局域网免密访问'), findsNothing);
    },
  );

  testWidgets('port validation and clipboard keep the token out of the URL', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      settings: const McpSettings(allowLan: true, bearerToken: 'opaque'),
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text']);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _tap(tester, '监听端口');
    for (final port in ['1023', '65536', '']) {
      await tester.enterText(find.byType(TextField), port);
      await _tap(tester, '保存');
      expect(find.text('请输入 1024–65535 的端口'), findsOneWidget);
      expect(container.read(mcpControllerProvider).settings.port, 17899);
    }
    await tester.enterText(find.byType(TextField), '65535');
    await _tap(tester, '保存');
    await _tap(tester, '复制连接地址');
    await _tap(tester, '复制 MCP 配置 JSON');
    expect(copied.first, 'http://192.168.10.111:65535/mcp');
    final config = jsonDecode(copied.last)['mcpServers']['slclash'];
    expect(config['url'], copied.first);
    expect(config['headers']['Authorization'], 'Bearer opaque');
    expect(find.textContaining('opaque'), findsNothing);
  });

  testWidgets(
    'compact dark layout handles missing LAN addresses and large text',
    (tester) async {
      await _mount(
        tester,
        compact: true,
        settings: const McpSettings(allowLan: true),
        ips: const [],
      );
      expect(find.text('未获取到局域网地址'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('127\\.0\\.0\\.1:17899/mcp')),
        findsOneWidget,
      );
      await _tap(tester, '访问密钥');
      await tester.enterText(find.byType(TextField), '无效');
      await _tap(tester, '保存');
      expect(find.textContaining('半角符号'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('English locale renders localized MCP controller error status', (
    tester,
  ) async {
    await _mount(tester, locale: const Locale('en'), failLoad: true);
    expect(
      find.text('Could not load MCP settings. Service stayed off.'),
      findsOneWidget,
    );
    expect(find.text('无法读取 MCP 设置，服务未开启'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
