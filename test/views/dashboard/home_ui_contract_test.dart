import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_editor.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ExitFailure extends NetworkDetection {
  int retries = 0;

  @override
  NetworkDetectionState build() => const NetworkDetectionState(
    isLoading: false,
    ipInfo: null,
    hasChecked: true,
  );

  @override
  void startCheck({bool force = false}) {
    if (force) retries++;
  }
}

Widget _homeContent() => DashboardModuleEditor(
  title: '仪表盘',
  heroBuilder: (layout) => HeroSessionPanel(
    session: HeroSession.idle,
    layout: layout,
    profileLabel: '演示订阅',
    mode: Mode.rule,
    dynamicColor: false,
    fill: const AlwaysStoppedAnimation(0),
    onChangeMode: (_) {},
    onAction: () {},
  ),
  moduleBuilder: (layout, module, {required preview, required sample}) =>
      OverviewModuleBlock(
        layout: layout,
        module: module,
        preview: preview,
        sample: sample,
      ),
);

void main() {
  for (final spec in StaticThemeSpec.values) {
    for (final width in [320.0, 384.0]) {
      testWidgets(
        'system bars and exit failure at ${spec.preset} ${spec.brightness} $width',
        (tester) async {
          final size = Size(width, 803);
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final detection = _ExitFailure();
          final pages = [
            for (final label in [
              PageLabel.dashboard,
              PageLabel.proxies,
              PageLabel.profiles,
              PageLabel.tools,
            ])
              NavigationItem(
                icon: const Icon(Icons.home),
                label: label,
                builder: (_) => label == PageLabel.dashboard
                    ? _homeContent()
                    : const SizedBox.shrink(),
              ),
          ];
          const groups = [Group(name: '自动选择', type: GroupType.Selector)];
          final container = ProviderContainer(
            overrides: [
              currentNavigationItemsStateProvider.overrideWith(
                (_) => NavigationItemsState(value: pages),
              ),
              viewSizeProvider.overrideWithBuild((_, _) => size),
              groupsProvider.overrideWithBuild((_, _) => groups),
              currentGroupsStateProvider.overrideWithValue(
                const GroupsState(value: groups),
              ),
              selectedProxyNameProvider.overrideWith((_, _) => '演示节点 01'),
              currentProfileProvider.overrideWithValue(null),
              profilesStreamProvider.overrideWith(
                (_) => Stream.value(const <Profile>[]),
              ),
              networkDetectionProvider.overrideWith(() => detection),
              dashboardModulesReadyProvider.overrideWithValue(true),
              dashboardModulesProvider.overrideWithBuild(
                (_, _) => const [DashboardModule.runtime, DashboardModule.exit],
              ),
            ],
          );
          globalState.container = container;
          addTearDown(container.dispose);
          final text = buildSlclashTextTheme();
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
                theme: ThemeData(
                  colorScheme: spec.colorScheme,
                  textTheme: text,
                  extensions: [
                    SurgeTheme.fromColors(
                      spec.colors,
                      stateColors: spec.stateColors,
                    ),
                    SurgeTypography.fromTextTheme(text),
                  ],
                ),
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    disableAnimations: true,
                    textScaler: TextScaler.linear(width == 320 ? 1.35 : 1),
                  ),
                  child: const HomePage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final region = find
              .descendant(
                of: find.byType(HomePage),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .first;
          final style = tester
              .widget<AnnotatedRegion<SystemUiOverlayStyle>>(region)
              .value;
          final icons = spec.brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark;
          expect(style.statusBarIconBrightness, icons);
          expect(style.systemNavigationBarIconBrightness, icons);
          expect(style.statusBarBrightness, spec.brightness);
          expect(find.text('超时'), findsNothing);
          expect(find.text('检测失败'), findsOneWidget);
          expect(detection.retries, 0);
          await tester.tap(find.text('点按重试'));
          await tester.pumpAndSettle();
          expect(detection.retries, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
