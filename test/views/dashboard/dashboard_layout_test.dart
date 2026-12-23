import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/widgets/network_overview_card.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DashboardResponsiveLayout _layout(
  double width, {
  double height = DashboardResponsiveLayout.referenceViewportHeight,
  double textScale = 1,
}) {
  return DashboardResponsiveLayout.fromViewport(
    viewportWidth: width,
    viewportHeight: height,
    textScaler: TextScaler.linear(textScale),
  );
}

void main() {
  test('dashboard surfaces consume the same responsive layout contract', () {
    final layout = _layout(384);
    final hero = SurgeDashboardHero(layout: layout);
    final network = OverviewTrafficBlock(layout: layout);

    expect(hero.layout, same(layout));
    expect(network.layout, same(layout));
    expect(const DashboardView(), isA<DashboardView>());
  });

  group('DashboardResponsiveLayout', () {
    test('uses the measured 384dp phone as the visual baseline', () {
      final layout = _layout(384);

      expect(layout.density, DashboardDensity.regular);
      expect(layout.geometryScale, 1);
      expect(layout.textScale, 1);
      expect(layout.pageHorizontalPadding, 16);
      expect(layout.cardGap, 14);
      expect(layout.requiresReflow, isFalse);
    });

    test('keeps the 360dp phone on the single-line layout', () {
      final layout = _layout(360);

      expect(layout.density, DashboardDensity.regular);
      expect(layout.geometryScale, 0.9375);
      expect(layout.textScale, 1);
      expect(layout.requiresReflow, isFalse);
    });

    test('uses compact density without reflowing a 320dp phone', () {
      final layout = _layout(320);

      expect(layout.density, DashboardDensity.compact);
      expect(layout.cardInnerWidth, greaterThan(230));
      expect(layout.requiresReflow, isFalse);
    });

    test('reflows only when the card cannot retain its primary rows', () {
      final layout = _layout(225);

      expect(layout.cardInnerWidth, lessThan(230));
      expect(layout.requiresReflow, isTrue);
    });

    test('uses a centered, bounded single column on wide screens', () {
      final layout = _layout(800);

      expect(layout.density, DashboardDensity.wide);
      expect(layout.contentMaxWidth, 520);
      expect(layout.geometryScale, 1.07);
      expect(layout.requiresReflow, isFalse);
    });

    test('preserves enlarged dashboard text without changing primary rows', () {
      final layout = _layout(384, textScale: 1.3);

      expect(layout.density, DashboardDensity.regular);
      expect(layout.requiresReflow, isFalse);
      expect(layout.textScale, 1.3);
      expect(layout.separateReadings, isTrue);
    });
  });
}
