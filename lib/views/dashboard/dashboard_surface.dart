import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum DashboardSurfaceVariant { control, matte, ambient }

const String _rawDashboardSurface = String.fromEnvironment(
  'SL_DASHBOARD_SURFACE',
);

/// Test-only override for exercising surface variants inside `flutter test`,
/// where [uiRenewalEnabled] is false. Ignored in profile and release builds.
@visibleForTesting
DashboardSurfaceVariant? debugDashboardSurfaceVariantOverride;

/// Resolves the active dashboard surface variant from dart-define and build
/// mode. Only `matte` and `ambient` take effect, in Profile or beta release builds.
DashboardSurfaceVariant resolveDashboardSurfaceVariant({
  String rawValue = _rawDashboardSurface,
  bool isProfileMode = uiRenewalEnabled,
}) {
  if (!isProfileMode) {
    return DashboardSurfaceVariant.control;
  }
  return switch (rawValue.trim()) {
    'matte' => DashboardSurfaceVariant.matte,
    'ambient' => DashboardSurfaceVariant.ambient,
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

  static const double _warmHueMin = 20.0;
  static const double _warmHueMax = 75.0;
  static const double _warmMaxSaturation = 0.10;
  static const double _defaultMaxSaturation = 0.24;
  static const double _lightAmbientLightness = 0.62;
  static const double _darkAmbientLightness = 0.42;
  static const double _lightAmbientBlend = 0.045;
  static const double _darkAmbientBlend = 0.065;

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
        border: Border.all(
          color: borderColor,
          width: surge.spacing.hairline,
        ),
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

  /// Returns an ambient body background decoration only for
  /// [DashboardSurfaceVariant.ambient]. Returns null for `control` and `matte`
  /// so the body remains an untouched flat `pageBackground`.
  static BoxDecoration? bodyDecoration({
    required SurgeTheme surge,
    required Brightness brightness,
    DashboardSurfaceVariant? variant,
  }) {
    final resolved = variant ?? currentDashboardSurfaceVariant();
    if (resolved != DashboardSurfaceVariant.ambient) {
      return null;
    }

    final isDark = brightness == Brightness.dark;
    final hsl = HSLColor.fromColor(surge.primary);
    final isWarmBand = hsl.hue >= _warmHueMin && hsl.hue <= _warmHueMax;
    final maxSaturation = isWarmBand
        ? _warmMaxSaturation
        : _defaultMaxSaturation;
    final ambientTone = hsl
        .withSaturation(hsl.saturation.clamp(0.0, maxSaturation))
        .withLightness(isDark ? _darkAmbientLightness : _lightAmbientLightness)
        .toColor();
    final ambientPeak = Color.lerp(
      surge.background,
      ambientTone,
      isDark ? _darkAmbientBlend : _lightAmbientBlend,
    )!;

    return BoxDecoration(
      color: surge.background,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.18, 0.46, 0.78, 1.0],
        colors: [
          surge.background,
          Color.lerp(surge.background, ambientPeak, 0.45)!,
          ambientPeak,
          Color.lerp(surge.background, ambientPeak, 0.55)!,
          surge.background,
        ],
      ),
    );
  }
}

/// Applies the dashboard body background while keeping `control` and `matte`
/// strictly isolated to a flat [ColoredBox].
class DashboardBodySurface extends StatelessWidget {
  const DashboardBodySurface({
    super.key,
    required this.surge,
    this.variant,
    required this.child,
  });

  final SurgeTheme surge;
  final DashboardSurfaceVariant? variant;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final decoration = DashboardSurface.bodyDecoration(
      surge: surge,
      brightness: Theme.of(context).brightness,
      variant: variant,
    );
    if (decoration == null) {
      return ColoredBox(color: surge.background, child: child);
    }
    return DecoratedBox(decoration: decoration, child: child);
  }
}
