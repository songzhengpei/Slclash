import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape.dart';
import 'package:fl_clash/widgets/surge/surge_nav_shape_scope.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

import 'widgets/surge_dashboard_hero.dart';

class DashboardView extends StatelessWidget {
  const DashboardView({super.key});

  @override
  Widget build(BuildContext context) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotBuild('dashboard_view');
    }
    final mediaQuery = MediaQuery.of(context);
    final surge = SurgeTheme.of(context);
    final pageBackground = surge.background;
    final bottomPadding = SurgeBottomNavLayout.mainPageBottomPadding(context);

    return MediaQuery(
      data: mediaQuery,
      child: CommonScaffold(
        title: context.appLocalizations.dashboard,
        backgroundColor: pageBackground,
        appBarActions: const [],
        titleVariant: SlAppBarTitleVariant.root,
        body: DashboardBodySurface(
          surge: surge,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final viewportSize = MediaQuery.sizeOf(context);
              final layout = DashboardResponsiveLayout.fromViewport(
                viewportWidth: constraints.maxWidth,
                viewportHeight: viewportSize.height,
                textScaler: MediaQuery.textScalerOf(context),
              );
              final floating = NavShapeScope.of(context) == NavShape.floating;
              final topPadding = floating
                  ? layout.geometry(9)
                  : layout.pageTopPadding;
              // The height allocator still subtracts the full layout.cardGap.
              final gapReduction = floating ? layout.geometry(2) : 0.0;
              final availableContentHeight =
                  (constraints.maxHeight -
                          topPadding -
                          bottomPadding +
                          gapReduction)
                      .clamp(0.0, double.infinity)
                      .toDouble();
              final networkNaturalHeight =
                  NetworkOverviewCardLayoutCalculator.naturalOuterHeightFor(
                    layout,
                  );
              final pageHeights = layout.resolvePageHeightAllocation(
                availableContentHeight: availableContentHeight,
                networkNaturalHeight: networkNaturalHeight,
              );

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  layout.pageHorizontalPadding,
                  topPadding,
                  layout.pageHorizontalPadding,
                  bottomPadding + DashboardResponsiveLayout.scrollEndBottomGap,
                ),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: layout.contentMaxWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SurgeDashboardHero(
                          layout: layout,
                          allocatedHeight: pageHeights.hasHeroExpansion
                              ? pageHeights.heroHeight
                              : null,
                        ),
                        SizedBox(height: layout.cardGap - gapReduction),
                        SurgeNetworkOverviewCard(layout: layout),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
