import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hero_identity.dart';

/// The three density modes used by every dashboard surface.
enum DashboardDensity { compact, regular, wide }

@immutable
class DashboardPageHeightAllocation {
  const DashboardPageHeightAllocation({
    required this.heroHeight,
    required this.networkHeight,
    required this.networkContentExpansionFraction,
  });

  final double heroHeight;
  final double networkHeight;
  final double networkContentExpansionFraction;

  bool get hasHeroExpansion => networkContentExpansionFraction > 0;
}

@immutable
class DashboardHeroContentLayout {
  const DashboardHeroContentLayout({
    required this.topRowToModeGap,
    required this.modeCardHeight,
    required this.controlsTopGap,
    required this.controlsGap,
  });

  final double topRowToModeGap;
  final double modeCardHeight;
  final double controlsTopGap;
  final double controlsGap;
}

class DashboardHeroLayoutCalculator {
  const DashboardHeroLayoutCalculator._();

  static DashboardHeroContentLayout layoutFor({
    required DashboardResponsiveLayout responsiveLayout,
    required double availableOuterHeight,
    bool sessionRow = heroIdentityEnabled,
  }) {
    final naturalOuterHeight = responsiveLayout.heroNaturalHeight;
    final extraHeight = math.max(0, availableOuterHeight - naturalOuterHeight);

    return DashboardHeroContentLayout(
      topRowToModeGap:
          responsiveLayout.legacy(sessionRow ? 4 : 16) + extraHeight * 0.32,
      modeCardHeight:
          responsiveLayout.statusHeight(sessionRow) + extraHeight * 0.38,
      controlsTopGap:
          responsiveLayout.legacy(sessionRow ? 0 : 12) + extraHeight * 0.16,
      controlsGap:
          responsiveLayout.legacy(sessionRow ? 4 : 12) + extraHeight * 0.14,
    );
  }
}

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
  static const double scrollEndBottomGap = 30;
  static const double viewportExpansionRampHeight = 48;
  static const double maxHeroExpansion = 24;
  static const double maxNetworkExpansion = 60;
  static const double heroExtraHeightFraction = 0.34;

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

  double get controlHeight =>
      math.max(legacy(34), 20 * textScale + geometry(8));

  // Keep the glass strip slim without shrinking the three tap targets.
  double get modeTrackHeight => math.max(34, controlHeight);
  double get modeHitHeight => math.max(44, modeTrackHeight);
  double get proxyFieldsHeight => math.max(44, 22 * textScale + 8);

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

  double get maxDashboardExpansion =>
      geometry(maxHeroExpansion + maxNetworkExpansion);

  /// FHD and WQHD use different physical pixel densities on the same phone,
  /// but their default logical viewport is identical.  Expansion therefore
  /// follows available logical height rather than physical density.
  double get viewportExpansionFraction {
    if (isWide || requiresReflow) return 0;
    return ((viewportHeight - referenceViewportHeight) /
            viewportExpansionRampHeight)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  DashboardPageHeightAllocation resolvePageHeightAllocation({
    required double availableContentHeight,
    required double networkNaturalHeight,
  }) {
    final naturalContentHeight =
        heroNaturalHeight + cardGap + networkNaturalHeight;
    final resolvedContentHeight = math.max(
      availableContentHeight,
      naturalContentHeight,
    );
    final surplusHeight = resolvedContentHeight - naturalContentHeight;
    final expansionFraction = viewportExpansionFraction;

    if (expansionFraction <= 0) {
      return DashboardPageHeightAllocation(
        heroHeight: heroNaturalHeight,
        networkHeight: math.max(
          networkNaturalHeight,
          resolvedContentHeight - heroNaturalHeight - cardGap,
        ),
        networkContentExpansionFraction: 0,
      );
    }

    if (surplusHeight <= maxDashboardExpansion) {
      final heroExtraHeight =
          surplusHeight * heroExtraHeightFraction * expansionFraction;
      return DashboardPageHeightAllocation(
        heroHeight: heroNaturalHeight + heroExtraHeight,
        networkHeight: networkNaturalHeight + surplusHeight - heroExtraHeight,
        networkContentExpansionFraction: expansionFraction,
      );
    }

    return DashboardPageHeightAllocation(
      heroHeight: heroNaturalHeight,
      networkHeight: networkNaturalHeight,
      networkContentExpansionFraction: 0,
    );
  }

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

  /// Status strip height. The session row no longer reserves room for network
  /// transport or elapsed time — neither appears in the strip any more.
  double statusHeight(bool sessionRow) =>
      sessionRow ? heroStatusHeight : legacy(80);

  /// Natural hero height derived from the rows it actually lays out. The old
  /// formula reserved 90 dp for a 48 dp strip and a fixed 252 dp total, which
  /// left a slab of dead space at the card's foot on taller viewports.
  double get heroNaturalHeight {
    final topRow = legacy(heroIdentityEnabled ? 44 : 28);
    final reflowExtra = requiresReflow ? legacy(36) : 0.0;
    final textExtra = requiresReflow
        ? legacy(48) * math.max(0, textScale - 1)
        : 0.0;
    if (heroIdentityEnabled) {
      return heroCardPadding +
          topRow +
          reflowExtra +
          textExtra +
          heroRowGap +
          heroStatusHeight +
          (heroRowGap - controlInset) +
          controlHitHeight +
          dockRowGap +
          controlHitHeight +
          heroCardPaddingBottom;
    }
    return legacy(18) +
        topRow +
        reflowExtra +
        textExtra +
        legacy(16) +
        statusHeight(false) +
        legacy(12 + 34 + 10 + 34 + 16);
  }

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
