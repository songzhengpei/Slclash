import 'dart:io';

import 'package:fl_clash/application.dart';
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

  group('Batch 5 audit regression fixes (STAB-026 ~ STAB-030)', () {
    testWidgets(
      'STAB-026: ApplicationState DeepLink message builder works above MaterialApp and link.dart registers onError',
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

        await AppLocalizations.load(const Locale('en'));
        final span = ApplicationState.buildInstallConfigMessageSpan(
          outerContext,
          'https://sub.example.com/api?token=abc',
        );
        expect(span.toPlainText(), contains('sub.example.com'));

        final linkSource = File('lib/common/link.dart').readAsStringSync();
        expect(linkSource, contains('onError:'));
      },
    );

    testWidgets(
      'STAB-027: HomePage mobile AnnotatedRegion computes light icons in dark mode and dark icons in light mode',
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
        const lightSpec = StaticThemeSpec.grayBlackLight;

        Widget buildApp(ThemeMode mode) => UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            themeMode: mode,
            theme: ThemeData(
              brightness: Brightness.light,
              colorScheme: lightSpec.colorScheme,
              textTheme: textTheme,
              extensions: [
                SurgeTypography.fromTextTheme(textTheme),
                SurgeTheme.fromColors(
                  lightSpec.colors,
                  stateColors: lightSpec.stateColors,
                ),
              ],
            ),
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
        );

        await tester.pumpWidget(buildApp(ThemeMode.dark));
        await tester.pumpAndSettle();

        final darkRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.descendant(
            of: find.byType(HomePage),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ),
        );
        expect(
          ThemeData.estimateBrightnessForColor(darkRegion.value.statusBarColor!),
          Brightness.dark,
        );
        expect(darkRegion.value.statusBarIconBrightness, Brightness.light);
        expect(darkRegion.value.systemNavigationBarIconBrightness, Brightness.light);
        expect(darkRegion.value.statusBarBrightness, Brightness.dark);

        await tester.pumpWidget(buildApp(ThemeMode.light));
        await tester.pumpAndSettle();

        final lightRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.descendant(
            of: find.byType(HomePage),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ),
        );
        expect(lightRegion.value.statusBarIconBrightness, Brightness.dark);
        expect(lightRegion.value.systemNavigationBarIconBrightness, Brightness.dark);
        expect(lightRegion.value.statusBarBrightness, Brightness.light);
      },
    );

    testWidgets(
      'STAB-029: Nested SystemBackBlock uses ref counting and guards disposed container',
      (tester) async {
        final container = ProviderContainer();
        globalState.container = container;

        final showOuter = ValueNotifier<bool>(true);
        final showInner = ValueNotifier<bool>(true);
        addTearDown(() {
          showOuter.dispose();
          showInner.dispose();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ValueListenableBuilder<bool>(
                valueListenable: showOuter,
                builder: (_, outerVisible, _) => outerVisible
                    ? SystemBackBlock(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: showInner,
                          builder: (_, innerVisible, _) => innerVisible
                              ? const SystemBackBlock(child: SizedBox.shrink())
                              : const SizedBox.shrink(),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(container.read(backBlockProvider), isTrue);

        // Unmounting only the inner SystemBackBlock keeps back navigation blocked.
        showInner.value = false;
        await tester.pump();
        await tester.pump();
        expect(container.read(backBlockProvider), isTrue);

        // Unmounting the outer SystemBackBlock unlocks back navigation.
        showOuter.value = false;
        await tester.pump();
        await tester.pump();
        expect(container.read(backBlockProvider), isFalse);

        // Remount and dispose container BEFORE post-frame callback runs; must not throw.
        showOuter.value = true;
        await tester.pump();
        await tester.pump();
        expect(container.read(backBlockProvider), isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump();
      },
    );

    test(
      'STAB-028: GlobalState.attach keeps isAttach=false on early disclaimer exit and _initApp runs disclaimer before network calls',
      () async {
        final state = GlobalState.testWithResult(() async => false);
        await state.attach();
        expect(state.isAttach, isFalse);

        final stateSource = await File('lib/state.dart').readAsString();
        final initStart = stateSource.indexOf('Future<bool> _initApp()');
        final initEnd = stateSource.indexOf('Future<bool> _handleFailedPreference()', initStart);
        final initBody = stateSource.substring(initStart, initEnd);
        expect(
          initBody.indexOf('handleDisclaimer()'),
          lessThan(initBody.indexOf('autoUpdateProfiles()')),
        );
        expect(
          initBody.indexOf('handleDisclaimer()'),
          lessThan(initBody.indexOf('autoCheckUpdate()')),
        );
      },
    );
  });
}
