import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/pop_scope.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 5 baseline: DeepLink parser & CoreManager collection gates', () {
    test('SubscriptionLink.parse accepts valid install-config & HTTP URLs', () {
      final clash = SubscriptionLink.parse(
        'clash://install-config?url=https%3A%2F%2Fsub.example.com%2Fapi%3Ftoken%3Dabc&name=Demo',
      );
      expect(clash?.url, 'https://sub.example.com/api?token=abc');
      expect(clash?.name, 'Demo');

      final meta = SubscriptionLink.parse(
        'clashmeta://install-config?url=https%3A%2F%2Fsub.example.com%2Fm',
      );
      expect(meta?.url, 'https://sub.example.com/m');

      expect(SubscriptionLink.parse('clash://other-host?url=https://a.b'), isNull);
      expect(SubscriptionLink.parse('javascript:alert(1)'), isNull);
    });

    test('CoreManager log & request gates require foreground + active surface', () {
      expect(
        shouldCollectCoreLogs(
          appForeground: true,
          currentPageLabel: PageLabel.logs,
        ),
        isTrue,
      );
      expect(
        shouldCollectCoreLogs(
          appForeground: false,
          currentPageLabel: PageLabel.logs,
        ),
        isFalse,
      );
      expect(
        shouldCollectCoreRequests(
          appForeground: true,
          currentPageLabel: PageLabel.tools,
          requestsViewActive: true,
        ),
        isTrue,
      );
      expect(
        shouldCollectCoreRequests(
          appForeground: false,
          currentPageLabel: PageLabel.requests,
          requestsViewActive: true,
        ),
        isFalse,
      );
    });
  });

  group('Batch 5 audit bug reproductions', () {
    testWidgets(
      'STAB-026: Reading context.typography above MaterialApp (as ApplicationState._initLink does) throws AssertionError',
      (tester) async {
        late BuildContext outerContext;
        final textTheme = buildSlclashTextTheme();
        const spec = StaticThemeSpec.grayBlackLight;

        await tester.pumpWidget(
          Builder(
            builder: (context) {
              outerContext = context;
              return MaterialApp(
                theme: ThemeData(
                  colorScheme: spec.colorScheme,
                  textTheme: textTheme,
                  extensions: [
                    SurgeTypography.fromTextTheme(textTheme),
                    SurgeTheme.fromColors(
                      spec.colors,
                      stateColors: spec.stateColors,
                    ),
                  ],
                ),
                home: const SizedBox.shrink(),
              );
            },
          ),
        );

        // Mirrors ApplicationState._initLink calling context.typography.body
        // from State<Application> whose BuildContext sits above MaterialApp.
        expect(() => outerContext.typography.body, throwsAssertionError);
      },
    );

    testWidgets(
      'STAB-027: HomePage mobile AnnotatedRegion hardcodes Brightness.dark icons even in dark mode',
      (tester) async {
        const size = Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        final fakeNavItems = [
          NavigationItem(
            icon: const Icon(Icons.dashboard),
            label: PageLabel.dashboard,
            builder: (_) => const SizedBox.shrink(),
          ),
          NavigationItem(
            icon: const Icon(Icons.public),
            label: PageLabel.proxies,
            builder: (_) => const SizedBox.shrink(),
          ),
        ];

        final container = ProviderContainer(
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => size),
            navigationStateProvider.overrideWithValue(
              NavigationState(
                pageLabel: PageLabel.dashboard,
                navigationItems: fakeNavItems,
                viewMode: ViewMode.mobile,
                locale: 'zh_CN',
                currentIndex: 0,
              ),
            ),
            currentNavigationItemsStateProvider.overrideWithValue(
              NavigationItemsState(value: fakeNavItems),
            ),
            isMobileViewProvider.overrideWithValue(true),
          ],
        );
        globalState.container = container;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          container.dispose();
        });

        final textTheme = buildSlclashTextTheme();
        const darkSpec = StaticThemeSpec.grayBlackDark;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              themeMode: ThemeMode.dark,
              darkTheme: ThemeData(
                brightness: Brightness.dark,
                colorScheme: darkSpec.colorScheme,
                textTheme: textTheme,
                extensions: [
                  SurgeTypography.fromTextTheme(textTheme),
                  SurgeTheme.fromColors(
                    darkSpec.colors,
                    stateColors: darkSpec.stateColors,
                  ),
                ],
              ),
              home: Builder(
                builder: (context) {
                  globalState.measure = Measure.of(context, 1);
                  return const HomePage();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.descendant(
            of: find.byType(HomePage),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ),
        );
        // Dark mode background paired with hardcoded dark icons (invisible on dark status bar).
        expect(
          ThemeData.estimateBrightnessForColor(region.value.statusBarColor!),
          Brightness.dark,
        );
        expect(region.value.statusBarIconBrightness, Brightness.dark);
        expect(region.value.systemNavigationBarIconBrightness, Brightness.dark);
      },
    );

    testWidgets(
      'STAB-029: Nested SystemBackBlock disposal clears boolean backBlockProvider while outer blocker remains mounted',
      (tester) async {
        final container = ProviderContainer();
        globalState.container = container;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          container.dispose();
        });

        final showInner = ValueNotifier<bool>(true);
        addTearDown(showInner.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SystemBackBlock(
                child: ValueListenableBuilder<bool>(
                  valueListenable: showInner,
                  builder: (_, visible, _) => visible
                      ? const SystemBackBlock(child: SizedBox.shrink())
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(container.read(backBlockProvider), isTrue);

        // Unmounting only the inner SystemBackBlock prematurely unlocks back navigation.
        showInner.value = false;
        await tester.pump();
        await tester.pump();
        expect(container.read(backBlockProvider), isFalse);
      },
    );

    test(
      'STAB-028: GlobalState.attach sets isAttach=true even when init returns early without completing startup',
      () async {
        final state = GlobalState.test(() async {
          // Mirrors _initApp returning early when handleDisclaimer() returns false.
          return;
        });
        await state.attach();
        expect(state.isAttach, isTrue);
      },
    );
  });
}
