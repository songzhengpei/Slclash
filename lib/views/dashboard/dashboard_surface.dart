import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum DashboardSurfaceVariant { control, matte }

const String _rawDashboardSurface = String.fromEnvironment(
  'SL_DASHBOARD_SURFACE',
);

/// Test-only override for exercising surface variants inside `flutter test`,
/// where [uiRenewalEnabled] is false. Ignored in profile and release builds.
@visibleForTesting
DashboardSurfaceVariant? debugDashboardSurfaceVariantOverride;

/// Resolves the active dashboard surface variant from dart-define and build
/// mode. Only the approved matte finish is enabled by the build parameter.
DashboardSurfaceVariant resolveDashboardSurfaceVariant({
  String rawValue = _rawDashboardSurface,
  bool isProfileMode = uiRenewalEnabled,
}) {
  if (!isProfileMode) {
    return DashboardSurfaceVariant.control;
  }
  return switch (rawValue.trim()) {
    'matte' => DashboardSurfaceVariant.matte,
    _ => DashboardSurfaceVariant.control,
  };
}

DashboardSurfaceVariant currentDashboardSurfaceVariant() {
  if (kDebugMode && debugDashboardSurfaceVariantOverride != null) {
    return debugDashboardSurfaceVariantOverride!;
  }
  return resolveDashboardSurfaceVariant();
}

/// Page-local surface decoration helpers shared only by DashboardView,
/// SurgeDashboardHero, and SurgeNetworkOverviewCard.
class DashboardSurface {
  const DashboardSurface._();

  static const double _lightTopHighlightMix = 0.40;
  static const double _lightBottomAnchorFillMix = 0.20;
  static const double _lightBottomDepthMix = 0.32;
  static const double _lightBorderAlpha = 0.72;
  static const double _lightShadowAlpha = 0.045;
  static const double _lightShadowBlur = 5.0;

  static const double _darkTopHighlightMix = 0.045;
  static const double _darkMidHighlightMix = 0.012;
  static const double _darkBottomDepthMix = 0.22;
  static const double _darkBorderHighlightMix = 0.06;
  static const double _darkBorderAlpha = 0.78;
  static const double _darkShadowAlpha = 0.24;
  static const double _darkShadowBlur = 4.0;

  static const double _contactShadowSpread = -1.0;
  static const Offset _contactShadowOffset = Offset(0, 1.5);

  static BoxDecoration cardDecoration({
    required SurgeTheme surge,
    required Brightness brightness,
    required BorderRadiusGeometry borderRadius,
    DashboardSurfaceVariant? variant,
  }) {
    final resolved = variant ?? currentDashboardSurfaceVariant();
    if (resolved == DashboardSurfaceVariant.control) {
      return BoxDecoration(
        color: surge.card,
        borderRadius: borderRadius,
        border: Border.all(
          color: surge.separator,
          width: surge.spacing.hairline,
        ),
      );
    }
    return _matteCardDecoration(
      surge: surge,
      brightness: brightness,
      borderRadius: borderRadius,
    );
  }

  static BoxDecoration _matteCardDecoration({
    required SurgeTheme surge,
    required Brightness brightness,
    required BorderRadiusGeometry borderRadius,
  }) {
    final isDark = brightness == Brightness.dark;
    if (isDark) {
      final borderColor = Color.lerp(
        surge.separator,
        Colors.white,
        _darkBorderHighlightMix,
      )!.withValues(alpha: _darkBorderAlpha);
      return BoxDecoration(
        color: surge.card,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: surge.spacing.hairline),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.18, 1.0],
          colors: [
            Color.lerp(surge.card, Colors.white, _darkTopHighlightMix)!,
            Color.lerp(surge.card, Colors.white, _darkMidHighlightMix)!,
            Color.lerp(surge.card, surge.background, _darkBottomDepthMix)!,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _darkShadowAlpha),
            blurRadius: _darkShadowBlur,
            spreadRadius: _contactShadowSpread,
            offset: _contactShadowOffset,
          ),
        ],
      );
    }

    final bottomAnchor = Color.lerp(
      surge.background,
      surge.fill,
      _lightBottomAnchorFillMix,
    )!;
    return BoxDecoration(
      color: surge.card,
      borderRadius: borderRadius,
      border: Border.all(
        color: surge.separator.withValues(alpha: _lightBorderAlpha),
        width: surge.spacing.hairline,
      ),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.22, 1.0],
        colors: [
          Color.lerp(surge.card, Colors.white, _lightTopHighlightMix)!,
          surge.card,
          Color.lerp(surge.card, bottomAnchor, _lightBottomDepthMix)!,
        ],
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: _lightShadowAlpha),
          blurRadius: _lightShadowBlur,
          spreadRadius: _contactShadowSpread,
          offset: _contactShadowOffset,
        ),
      ],
    );
  }
}

/// Applies the dashboard body background while keeping `control` and `matte`
/// strictly isolated to a flat [ColoredBox].
class DashboardBodySurface extends StatelessWidget {
  const DashboardBodySurface({
    super.key,
    required this.surge,
    required this.child,
  });

  final SurgeTheme surge;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: surge.background, child: child);
}
