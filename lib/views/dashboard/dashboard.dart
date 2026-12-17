import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_editor.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'widgets/surge_dashboard_hero.dart';

class DashboardView extends ConsumerWidget {
  const DashboardView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotBuild('dashboard_view');
    }
    final mediaQuery = MediaQuery.of(context);
    final surge = SurgeTheme.of(context);
    final pageBackground = surge.background;
    final bottomPadding = SurgeBottomNavLayout.mainPageBottomPadding(context);
    final title = context.appLocalizations.dashboard;
    if (overviewChartEnabled) {
      return DashboardModuleEditor(
        title: title,
        heroBuilder: (layout) => SurgeDashboardHero(layout: layout),
        moduleBuilder: (layout, module, {required preview, required sample}) =>
            OverviewModuleBlock(
              layout: layout,
              module: module,
              preview: preview,
              sample: sample,
            ),
      );
    }
    return MediaQuery(
      data: mediaQuery,
      child: CommonScaffold(
        title: title,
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
              final topPadding = layout.pageTopPadding;
              final availableContentHeight =
                  (constraints.maxHeight - topPadding - bottomPadding)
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
                        SizedBox(height: layout.cardGap),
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
