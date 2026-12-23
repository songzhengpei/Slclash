import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/widgets/dashboard_bento_grid.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_metrics.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('usage tiles share a title-first layout and aligned footers', (
    tester,
  ) async {
    final layout = DashboardResponsiveLayout.fromViewport(
      viewportWidth: 384,
      viewportHeight: 854,
      textScaler: TextScaler.noScaling,
    );
    final metrics = DashboardBentoMetrics(layout);
    const spec = StaticThemeSpec.grayBlackLight;
    final text = buildSlclashTextTheme();
    const modules = [
      DashboardModule.today,
      DashboardModule.ruleHits,
      DashboardModule.subscription,
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          theme: ThemeData(
            colorScheme: spec.colorScheme,
            textTheme: text,
            extensions: [
              SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
              SurgeTypography.fromTextTheme(text),
            ],
          ),
          home: Scaffold(
            body: DashboardBentoTileScope(
              browsing: true,
              child: Wrap(
                children: [
                  for (final module in modules)
                    SizedBox(
                      key: ValueKey(module),
                      width: 170,
                      height: metrics.unit1x1Height,
                      child: OverviewModuleBlock(
                        module: module,
                        layout: layout,
                        preview: true,
                        sample: true,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    Offset? reference;
    for (final module in modules) {
      final tile = find.byKey(ValueKey(module));
      final grid = find.descendant(
        of: tile,
        matching: find.byType(DashboardTileGrid),
      );
      final flex = tester.renderObject<RenderFlex>(grid);
      double centre(RenderBox child) =>
          child.localToGlobal(child.size.center(Offset.zero)).dy -
          tester.getTopLeft(tile).dy;
      final anchors = Offset(centre(flex.firstChild!), centre(flex.lastChild!));
      final title = module == DashboardModule.subscription
          ? '订阅用量'
          : module.label(true);
      final label = find.descendant(of: tile, matching: find.text(title));
      expect(
        tester.getCenter(label).dy - tester.getTopLeft(tile).dy,
        closeTo(anchors.dx, .1),
      );
      reference ??= anchors;
      expect(
        (reference - anchors).distance,
        lessThan(.1),
        reason: '$module $anchors vs $reference',
      );
    }
  });
}
