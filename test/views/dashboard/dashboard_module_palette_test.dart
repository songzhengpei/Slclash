import 'dart:math' as math;

import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules_rows.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_chart.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final layout = DashboardResponsiveLayout.fromViewport(
    viewportWidth: 384,
    viewportHeight: 854,
    textScaler: TextScaler.noScaling,
  );
  final text = buildSlclashTextTheme();
  final themes = [
    for (final spec in StaticThemeSpec.values)
      (
        spec.colorScheme,
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      ),
    for (final brightness in Brightness.values)
      ...[
        ColorScheme.fromSeed(
          seedColor: Colors.deepOrange,
          brightness: brightness,
        ),
      ].map((scheme) => (scheme, SurgeTheme.fromColorScheme(scheme))),
  ];
  for (final (scheme, surge) in themes) {
    testWidgets('tile palette follows ${surge.family} ${surge.brightness}', (
      tester,
    ) async {
      Widget sample(DashboardModule module) => SizedBox(
        width: module.span == BentoSpan.half ? 170 : 352,
        height: 130,
        child: OverviewModuleBlock(
          module: module,
          layout: layout,
          preview: true,
          sample: true,
        ),
      );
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
              colorScheme: scheme,
              textTheme: text,
              extensions: [surge, SurgeTypography.fromTextTheme(text)],
            ),
            home: Scaffold(
              body: DashboardBentoTileScope(
                browsing: true,
                child: Column(
                  children: [
                    Row(
                      children: [
                        sample(DashboardModule.ruleHits),
                        sample(DashboardModule.today),
                        sample(DashboardModule.latency),
                      ],
                    ),
                    Row(
                      children: [
                        sample(DashboardModule.runtime),
                        sample(DashboardModule.health),
                        sample(DashboardModule.subscription),
                      ],
                    ),
                    sample(DashboardModule.usage),
                    sample(DashboardModule.traffic),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scope = tester.getRect(find.text('仅代理').first);
      final elapsed = tester.getRect(find.text('01:27:36'));
      final flags = find.byKey(const ValueKey('dashboard-station-flag'));
      expect(flags, findsNWidgets(3));
      expect(tester.getSize(flags.first).width, layout.geometry(21));
      expect(scope.right, lessThan(elapsed.left));
      expect(scope.center.dy, closeTo(elapsed.center.dy, .01));
      expect(
        scope.top,
        greaterThan(tester.getBottomLeft(find.text('今日用量')).dy),
      );
      final week = find.byWidgetPredicate(
        (w) => w is OverviewModuleBlock && w.module == DashboardModule.usage,
      );
      final heading = find.text('近七天');
      final days = find.text('已记录 6/7 天');
      final headingStyle = tester.widget<Text>(heading).style!;
      final daysStyle = tester.widget<Text>(days).style!;
      expect(headingStyle.fontSize, daysStyle.fontSize);
      expect(headingStyle.fontWeight, daysStyle.fontWeight);
      expect(
        tester.getTopRight(week).dx - tester.getTopRight(days).dx,
        closeTo(layout.geometry(16), .1),
      );
      final weekTotal = find.byKey(const ValueKey('usage-week-total'));
      expect(
        tester.getCenter(weekTotal).dx,
        closeTo(tester.getCenter(week).dx, .01),
      );
      expect(
        tester.getTopLeft(heading).dx - tester.getTopLeft(week).dx,
        closeTo(layout.geometry(16), .1),
      );
      expect(
        tester.widget<Text>(weekTotal).style!.fontSize,
        greaterThan(headingStyle.fontSize!),
      );
      for (final (label, value) in [('今日用量', '128MB'), ('订阅用量', '36.2GB')]) {
        final amount = find.byWidgetPredicate(
          (w) => w is Text && w.semanticsLabel == value,
        );
        expect(
          tester.getCenter(find.text(label)).dy,
          lessThan(tester.getCenter(amount).dy),
        );
      }
      expect(
        tester.getCenter(find.text('规则命中')).dy,
        lessThan(tester.getCenter(find.text('52%')).dy),
      );
      expect(
        tester.getCenter(find.text('直连')).dx,
        lessThan(tester.getCenter(find.text('拦截')).dx),
      );
      final p = surge.semantic.palette;
      final chart = tester.widget<OverviewTrafficChart>(
        find.byType(OverviewTrafficChart),
      );
      expect(chart.uploadColor, surge.dashboardSecondary);
      expect(chart.downloadColor, surge.dashboardPrimary);
      expect(chart.uploadColor, isNot(chart.downloadColor));
      if (surge.family != SurgeColorFamily.grayBlack) {
        expect(
          chart.downloadColor,
          surge.readableInk(surge.primary, surge.card),
        );
        expect(chart.uploadColor, isNot(p.latencySlow));
        expect(chart.downloadColor, isNot(p.latencyGood));
      }
      expect(tester.widget<Text>(weekTotal).style!.color, chart.downloadColor);
      expect(
        tester.widget<Text>(find.text('52%')).style!.color,
        chart.downloadColor,
      );
      for (final (label, ink) in [
        ('策略', surge.dashboardPrimary),
        ('直连', surge.dashboardSecondary),
        ('拦截', p.latencyFailed),
      ]) {
        expect(tester.widget<Text>(find.text(label)).style!.color, ink);
        final a = ink.computeLuminance() + .05;
        final b = surge.card.computeLuminance() + .05;
        expect(math.max(a, b) / math.min(a, b), greaterThanOrEqualTo(4.5));
      }
      final station = find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == '68ms',
      );
      expect(tester.widget<Text>(station).style!.color, surge.dashboardPrimary);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .color,
        surge.dashboardPrimary,
      );
      final current = tester.widget<Container>(
        find.byKey(const ValueKey('usage-column-0')),
      );
      expect(
        (current.decoration! as BoxDecoration).color,
        surge.dashboardPrimary,
      );
      expect(find.byKey(const ValueKey('usage-column-4')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
