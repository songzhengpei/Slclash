import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The three density modes used by every dashboard surface.
enum DashboardDensity { compact, regular, wide }

/// Immutable, page-level responsive contract for the dashboard.
///
/// The reference viewport is the user's 384dp-wide phone. Geometry remains
/// responsive here; typography is owned by the app's semantic text system.
@immutable
class DashboardResponsiveLayout {
  const DashboardResponsiveLayout._({
    required this.density,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.geometryScale,
    required this.textScale,
    required this.pageHorizontalPadding,
    required this.pageTopPadding,
    required this.cardGap,
    required this.contentMaxWidth,
    required this.cardInnerWidth,
    required this.requiresReflow,
  });

  static const double referenceViewportWidth = 384;
  static const double referenceViewportHeight = 853.3333333333334;
  static const double compactBreakpoint = 360;
  static const double wideBreakpoint = 600;
  static const double wideContentMaxWidth = 520;
  static const double reflowCardInnerWidth = 230;

  final DashboardDensity density;
  final double viewportWidth;
  final double viewportHeight;
  final double geometryScale;
  final double textScale;
  final double pageHorizontalPadding;
  final double pageTopPadding;
  final double cardGap;
  final double contentMaxWidth;
  final double cardInnerWidth;
  final bool requiresReflow;

  bool get isCompact => density == DashboardDensity.compact;
  bool get isWide => density == DashboardDensity.wide;
  // At 384 dp the three station readings still fit at 1.2×.
  bool get separateReadings =>
      requiresReflow ||
      textScale > 1.2 ||
      (textScale > 1.15 && cardInnerWidth < 300);

  /// Visual height shared by the mode track and the group/node plate so the
  /// two dock rows stay optically level at every text scale. Deriving both
  /// from one formula is what keeps them equal; comparing two independent
  /// `max()` calls is what made them drift apart (36 dp vs 38 dp).
  double get controlRowHeight =>
      math.max(geometry(38), 22 * textScale + geometry(10));

  /// Layout box for a dock row: at least the 44 dp touch target.
  double get controlHitHeight => math.max(44, controlRowHeight);

  /// Distance from a dock row's visual plate to its touch-target edge. Any
  /// gap bordering a dock row must subtract this to land on the intended
  /// *visual* spacing.
  double get controlInset => (controlHitHeight - controlRowHeight) / 2;

  /// Visual gap between hero rows.
  double get heroRowGap => geometry(10);

  /// Visual gap between the two dock rows' touch targets.
  double get dockRowGap => math.max(0.0, heroRowGap - controlInset * 2);

  /// Card padding that reads as [heroCardPadding] once the dock's bottom
  /// touch-target inset is taken into account.
  double get heroCardPadding => geometry(16);
  double get heroCardPaddingBottom => heroCardPadding - controlInset;

  /// All three plates share a visual height, including at large text scales.
  double get heroStatusHeight => controlRowHeight;

  /// Scales a visual token whose reference value is measured on the 384dp
  /// reference viewport.
  double geometry(double referenceValue) => referenceValue * geometryScale;

  /// Keeps icon geometry in step with the semantic text beside it.
  double textIcon(double referenceValue) =>
      referenceValue * geometryScale * textScale;

  /// Preserves dimensions which previously used `value * layoutScale` at the
  /// reference viewport, while making that scaling shared by both cards.
  double legacy(double value) => value * geometryScale;

  double get cardRadius => geometry(26);
  double get cardHorizontalPadding => geometry(18);

  factory DashboardResponsiveLayout.fromViewport({
    required double viewportWidth,
    required double viewportHeight,
    required TextScaler textScaler,
  }) {
    final isWide = viewportWidth > wideBreakpoint;
    final isCompact = viewportWidth < compactBreakpoint;
    final density = isWide
        ? DashboardDensity.wide
        : isCompact
        ? DashboardDensity.compact
        : DashboardDensity.regular;
    final widthRatio = viewportWidth / referenceViewportWidth;
    final geometryScale = widthRatio.clamp(0.86, 1.07).toDouble();
    final pageHorizontalPadding = isWide ? 32.0 : 16 * geometryScale;
    final contentWidth = math
        .min(
          math.max(0, viewportWidth - pageHorizontalPadding * 2),
          isWide ? wideContentMaxWidth : double.infinity,
        )
        .toDouble();
    final cardInnerWidth = math
        .max(0, contentWidth - (18 * geometryScale * 2))
        .toDouble();
    final textScale = textScaler.scale(1.0);

    return DashboardResponsiveLayout._(
      density: density,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      geometryScale: geometryScale,
      textScale: textScale,
      pageHorizontalPadding: pageHorizontalPadding,
      pageTopPadding: 16 * geometryScale,
      cardGap: 14 * geometryScale,
      contentMaxWidth: isWide ? wideContentMaxWidth : double.infinity,
      cardInnerWidth: cardInnerWidth,
      // Only a genuinely narrow card switches to the structural reflow
      // fallback. Text scaling is never capped here.
      requiresReflow: cardInnerWidth < reflowCardInnerWidth,
    );
  }
}

/// Absorb a small width deficit on a fixed 1×1 tile. For longer names,
/// truncate at a readable size instead of shrinking text without a limit.
class DashboardTileLabel extends StatelessWidget {
  const DashboardTileLabel(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              constraints.maxWidth * (text.runes.length <= 4 ? 1.3 : 1.18),
        ),
        child: Text(
          text,
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

/// Propagates layout and chrome hints from an enclosing Bento row to its tile.
class DashboardBentoTileScope extends InheritedWidget {
  const DashboardBentoTileScope({
    super.key,
    this.suppressTrailing = false,
    this.browsing = false,
    required super.child,
  });

  final bool suppressTrailing;
  // The editor, drag overlay and library keep explicit module names.
  final bool browsing;
  static bool browsingOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DashboardBentoTileScope>()
          ?.browsing ??
      false;

  static bool present(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DashboardBentoTileScope>() !=
      null;

  static bool suppressTrailingOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<DashboardBentoTileScope>()
            ?.suppressTrailing ??
        false;
  }

  @override
  bool updateShouldNotify(DashboardBentoTileScope oldWidget) =>
      browsing != oldWidget.browsing ||
      suppressTrailing != oldWidget.suppressTrailing;
}
