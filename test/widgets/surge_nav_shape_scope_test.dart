import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('pages outside the mobile scope retain original spacing', (
    tester,
  ) async {
    const page = SizedBox.shrink();
    await tester.pumpWidget(page);
    expect(
      NavShapeScope.of(tester.element(find.byWidget(page))),
      NavShape.original,
    );
  });

  for (final size in [
    const Size(384, 853.3333333333334),
    const Size(360, 640),
  ]) {
    testWidgets(
      'switching shapes preserves dashboard state and scroll at $size',
      (tester) async {
        addTearDown(tester.view.reset);
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        final shape = ValueNotifier(NavShape.original);
        addTearDown(shape.dispose);
        final textTheme = buildSlclashTextTheme();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              uiAutoRefreshEnabledProvider.overrideWithValue(false),
              appForegroundProvider.overrideWithValue(true),
              currentPageLabelProvider.overrideWithValue(PageLabel.dashboard),
              profilesStreamProvider.overrideWith(
                (ref) => const Stream<List<Profile>>.empty(),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              theme: ThemeData(
                textTheme: textTheme,
                extensions: [
                  SurgeTheme.light(),
                  SurgeTypography.fromTextTheme(textTheme),
                ],
              ),
              home: NavShapeScope(
                notifier: shape,
                child: const DashboardView(),
              ),
            ),
          ),
        );
        await tester.pump();
        final hero = find.byType(SurgeDashboardHero);
        final network = find.byType(SurgeNetworkOverviewCard);
        final state = tester.state(hero);
        final scroll = Scrollable.of(tester.element(hero)).position;
        final view = find.ancestor(
          of: hero,
          matching: find.byType(SingleChildScrollView),
        );
        final layout = tester.widget<SurgeDashboardHero>(hero).layout;
        final bottom =
            SurgeBottomNavLayout.mainPageBottomPadding(tester.element(hero)) +
            DashboardResponsiveLayout.scrollEndBottomGap;
        if (size.width == 360) {
          scroll.jumpTo(20);
          await tester.pump();
        }
        final offset = scroll.pixels;
        final baseline = tester.getRect(network);
        for (final variant in [...NavShape.values, NavShape.original]) {
          shape.value = variant;
          await tester.pump();
          final floating = variant == NavShape.floating;
          final padding =
              tester.widget<SingleChildScrollView>(view).padding! as EdgeInsets;
          expect(padding.top, layout.geometry(floating ? 9 : 16));
          expect(padding.bottom, bottom);
          expect(tester.state(hero), same(state));
          expect(Scrollable.of(tester.element(hero)).position, same(scroll));
          expect(scroll.pixels, offset);
          final rect = tester.getRect(network);
          expect(rect.size, baseline.size);
          expect(
            rect.bottom,
            closeTo(
              baseline.bottom - (floating ? layout.geometry(9) : 0),
              0.01,
            ),
          );
          expect(
            rect.top - tester.getRect(hero).bottom,
            closeTo(layout.geometry(floating ? 14 : 16), 0.01),
          );
        }
      },
    );
  }
}
