import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/application_setting.dart';
import 'package:fl_clash/plugins/app.dart' show app;
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart' show SurgeSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  required Widget page,
  bool dark = false,
  Locale locale = const Locale('zh', 'CN'),
  double width = 384,
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 803));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803))],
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
            child: page,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets(
    'Android settings are organized into three semantic groups with six switches',
    (tester) async {
      final c = await _mount(tester, page: const ApplicationSettingView());
      final groups = find.byType(SurgeListSurface);
      expect(groups, findsNWidgets(3));
      expect(find.text('启动与后台'), findsOneWidget);
      expect(find.text('连接与统计'), findsOneWidget);
      expect(find.text('更新'), findsOneWidget);
      final labels = AppLocalizations.of(tester.element(groups.first));
      for (final title in [
        '打开应用时启动代理',
        labels.exclude,
        '划掉最近任务保持连接',
        labels.autoCloseConnections,
        labels.onlyStatisticsProxy,
        labels.autoCheckUpdate,
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text(labels.minimizeOnExit), findsNothing);
      expect(find.text(labels.tabAnimation), findsNothing);
      expect(find.text(labels.tabAnimationDesc), findsNothing);
      final original = c.read(appSettingProvider);
      final switches = find.byType(SurgeSwitch);
      expect(switches, findsNWidgets(6));
      for (var i = 0; i < 6; i++) {
        expect(tester.widget<SurgeSwitch>(switches.at(i)).glass, isTrue);
        await tester.tapAt(tester.getCenter(switches.at(i)));
        await tester.pumpAndSettle();
      }
      expect(
        c.read(appSettingProvider),
        original.copyWith(
          autoRun: !original.autoRun,
          hidden: !original.hidden,
          keepVpnOnTaskRemoved: !original.keepVpnOnTaskRemoved,
          closeConnections: !original.closeConnections,
          onlyStatisticsProxy: !original.onlyStatisticsProxy,
          autoCheckUpdate: !original.autoCheckUpdate,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('narrow English dark application settings reflow', (
    tester,
  ) async {
    await _mount(
      tester,
      page: const ApplicationSettingView(),
      width: 320,
      scale: 1.8,
      dark: true,
      locale: const Locale('en'),
    );
    expect(find.text('Start proxy when opening the app'), findsOneWidget);
    await tester.scrollUntilVisible(find.byType(AutoCheckUpdateItem), 200);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('back backgrounds Android even with a legacy exit preference', (
    tester,
  ) async {
    final c = await _mount(tester, page: const SizedBox());
    c
        .read(appSettingProvider.notifier)
        .update((settings) => settings.copyWith(minimizeOnExit: false));
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    final channel = app!.methodChannel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final action = c.read(systemActionProvider.notifier);
    c.read(backBlockProvider.notifier).backBlock();
    await action.handleBackOrExit();
    expect(calls, isEmpty);
    c.read(backBlockProvider.notifier).unBackBlock();
    await action.handleBackOrExit();
    expect(calls, ['moveTaskToBack']);
  });
  testWidgets('settings use grouped surfaces by default', (tester) async {
    await _mount(tester, page: const ApplicationSettingView());
    expect(find.byType(SurgeListSurface), findsWidgets);
  });
}
