import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/application_setting.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/advanced.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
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
    overrides: [
      viewSizeProvider.overrideWithBuild((_, _) => Size(width, 803)),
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
  testWidgets('advanced settings point to the three original pages', (
    tester,
  ) async {
    await _mount(tester, page: const AdvancedConfigView(renewal: true));
    expect(find.byType(SurgeListSurface), findsOneWidget);
    expect(find.byIcon(SurgeIcons.chevronRight), findsNWidgets(3));
    final pages = tester
        .widgetList<ListItem>(find.byType(ListItem))
        .map((tile) => (tile.delegate as OpenDelegate).widget.runtimeType);
    expect(pages, [AccessView, AddedRulesView, ScriptsView]);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'two Android application groups retain seven independent settings',
    (tester) async {
      final c = await _mount(
        tester,
        page: const ApplicationSettingView(renewal: true),
      );
      expect(find.byType(SurgeListSurface), findsNWidgets(2));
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
  for (final page in const [
    AdvancedConfigView(renewal: true),
    ApplicationSettingView(renewal: true),
  ]) {
    testWidgets('narrow English dark layout reflows for ${page.runtimeType}', (
      tester,
    ) async {
      await _mount(
        tester,
        page: page,
        width: 320,
        scale: 1.8,
        dark: true,
        locale: const Locale('en'),
      );
      await tester.fling(find.byType(ListView), const Offset(0, -1800), 2200);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('debug keeps the original layout by default', (tester) async {
    expect(const AdvancedConfigView().renewal, isFalse);
    expect(const ApplicationSettingView().renewal, isFalse);
    await _mount(tester, page: const AdvancedConfigView());
    expect(find.byType(SurgeListSurface), findsNothing);
  });
}
