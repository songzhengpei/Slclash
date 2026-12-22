import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/application_setting.dart';
import 'package:fl_clash/views/config/settings_groups.dart';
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
    'two Android application groups retain seven independent settings',
    (tester) async {
      final c = await _mount(
        tester,
        page: const ApplicationSettingView(renewal: true),
      );
      expect(SettingsGlyph.values.map((glyph) => glyph.name), [
        'minimize',
        'run',
        'hidden',
        'animate',
        'close',
        'usage',
        'update',
      ]);
      final groups = find.byType(SurgeListSurface);
      expect(groups, findsNWidgets(2));
      expect(find.text('启动与显示'), findsOneWidget);
      expect(find.text('连接与维护'), findsOneWidget);
      final labels = AppLocalizations.of(tester.element(groups.first));
      final rows = [
        [
          labels.minimizeOnExit,
          labels.autoRun,
          labels.exclude,
          labels.tabAnimation,
        ],
        [
          labels.autoCloseConnections,
          labels.onlyStatisticsProxy,
          labels.autoCheckUpdate,
        ],
      ];
      for (final (i, titles) in rows.indexed) {
        final group = groups.at(i);
        expect(
          find.descendant(of: group, matching: find.byType(SurgeSwitch)),
          findsNWidgets(titles.length),
        );
        for (final title in titles) {
          expect(
            find.descendant(of: group, matching: find.text(title)),
            findsOneWidget,
          );
        }
      }
      expect(find.text(labels.tabAnimationDesc), findsNothing);
      final original = c.read(appSettingProvider);
      final switches = find.byType(SurgeSwitch);
      expect(switches, findsNWidgets(7));
      for (var i = 0; i < 7; i++) {
        expect(tester.widget<SurgeSwitch>(switches.at(i)).glass, isTrue);
        await tester.tapAt(tester.getCenter(switches.at(i)));
        await tester.pumpAndSettle();
      }
      expect(
        c.read(appSettingProvider),
        original.copyWith(
          minimizeOnExit: !original.minimizeOnExit,
          autoRun: !original.autoRun,
          hidden: !original.hidden,
          isAnimateToPage: !original.isAnimateToPage,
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
      page: const ApplicationSettingView(renewal: true),
      width: 320,
      scale: 1.8,
      dark: true,
      locale: const Locale('en'),
    );
    final maintenance = find.text('Connections & maintenance');
    await tester.scrollUntilVisible(maintenance, 200);
    await tester.pumpAndSettle();
    expect(maintenance, findsOneWidget);
    await tester.scrollUntilVisible(find.byType(AutoCheckUpdateItem), 200);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('debug keeps the original layout by default', (tester) async {
    expect(const ApplicationSettingView().renewal, isFalse);
    await _mount(tester, page: const ApplicationSettingView());
    expect(find.byType(SurgeListSurface), findsNothing);
  });
}
