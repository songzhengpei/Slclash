import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:flutter/material.dart';

import 'dashboard_control_finish.dart';
import 'dashboard_control_surface.dart';
import 'dashboard_frosted_surface.dart';
import 'surge_glass.dart';
import 'surge_pressable.dart';
import 'surge_theme_extension.dart';

/// Two equal selection targets in a shared pill.
///
/// The caller supplies dimensions so dense dashboard layouts retain their
/// established geometry while future pages share the same interaction model.
class SurgeDualSelectBar extends StatelessWidget {
  const SurgeDualSelectBar({
    super.key,
    required this.firstLabel,
    required this.secondLabel,
    required this.onFirstTap,
    required this.onSecondTap,
    required this.height,
    required this.padding,
    required this.radius,
    required this.itemRadius,
    required this.dividerHeight,
    required this.dividerMargin,
    required this.labelStyle,
    required this.iconSize,
    required this.labelGap,
    this.itemVerticalInset = 0,
    this.dashboardStyle = false,
    this.glass04 = SurgeGlass.enabled,
    this.finish,
    this.firstSemanticLabel,
    this.secondSemanticLabel,
  });

  final String firstLabel;
  final String secondLabel;
  final VoidCallback? onFirstTap;
  final VoidCallback? onSecondTap;
  final double height;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double itemRadius;
  final double dividerHeight;
  final double dividerMargin;
  final TextStyle labelStyle;
  final double iconSize;
  final double labelGap;
  final double itemVerticalInset;
  final bool dashboardStyle;
  final bool glass04;
  final DashboardControlFinish? finish;

  /// Dashboard field names. The selected values are announced separately.
  final String? firstSemanticLabel;
  final String? secondSemanticLabel;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    if (dashboardStyle) {
      return buildDashboardFinish(
        finish,
        (style) => _buildDashboardFields(surge, style),
      );
    }
    return Container(
      width: double.infinity,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: surge.fill,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _SurgeDualSelectTarget(
              label: firstLabel,
              onTap: onFirstTap,
              radius: itemRadius,
              labelStyle: labelStyle,
              iconSize: iconSize,
              labelGap: labelGap,
              verticalInset: itemVerticalInset,
            ),
          ),
          Container(
            width: 1,
            height: dividerHeight,
            margin: EdgeInsets.symmetric(horizontal: dividerMargin),
            color: surge.separator,
          ),
          Expanded(
            child: _SurgeDualSelectTarget(
              label: secondLabel,
              onTap: onSecondTap,
              radius: itemRadius,
              labelStyle: labelStyle,
              iconSize: iconSize,
              labelGap: labelGap,
              verticalInset: itemVerticalInset,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardFields(SurgeTheme surge, DashboardControlFinish style) {
    final corner = Radius.circular(height / 2);
    Widget field(
      String label,
      String? name,
      VoidCallback? onTap,
      BorderRadiusDirectional corners,
    ) {
      final enabled = onTap != null;
      return Expanded(
        child: Semantics(
          container: true,
          excludeSemantics: true,
          button: true,
          enabled: enabled,
          label: name ?? label,
          value: name == null ? null : label,
          onTap: onTap,
          child: SurgePressable(
            compact: true,
            scaleFeedback: false,
            overlayOpacity: 0.06,
            borderRadius: corners,
            enabled: enabled,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle.copyWith(color: surge.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 3),
                  SlIcon(
                    SurgeIcons.expand,
                    size: iconSize,
                    color: enabled
                        ? surge.textSecondary
                        : surge.textSecondary.withValues(alpha: 0.35),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final fields = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field(
          firstLabel,
          firstSemanticLabel,
          onFirstTap,
          BorderRadiusDirectional.horizontal(start: corner),
        ),
        Center(
          child: Container(
            width: 0.75,
            height: 14,
            color: surge.textSecondary.withValues(alpha: 0.22),
          ),
        ),
        field(
          secondLabel,
          secondSemanticLabel,
          onSecondTap,
          BorderRadiusDirectional.horizontal(end: corner),
        ),
      ],
    );
    final base = Color.lerp(surge.card, surge.fill, 0.85)!;
    final corners = BorderRadius.all(corner);
    if (style == DashboardControlFinish.original) {
      return Container(
        height: height,
        decoration: BoxDecoration(color: base, borderRadius: corners),
        child: fields,
      );
    }
    return SizedBox(
      height: height,
      child: glass04
          ? DashboardFrostedSurface(
              base: surge.fill,
              radius: corners,
              track: false,
              glass04: true,
              child: fields,
            )
          : DashboardControlSurface(base: base, radius: corners, child: fields),
    );
  }
}

class _SurgeDualSelectTarget extends StatelessWidget {
  const _SurgeDualSelectTarget({
    required this.label,
    required this.onTap,
    required this.radius,
    required this.labelStyle,
    required this.iconSize,
    required this.labelGap,
    required this.verticalInset,
  });

  final String label;
  final VoidCallback? onTap;
  final double radius;
  final TextStyle labelStyle;
  final double iconSize;
  final double labelGap;
  final double verticalInset;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalInset),
      child: SurgePressable(
        compact: true,
        scaleFeedback: false,
        overlayOpacity: 0.04,
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle.copyWith(color: surge.textPrimary),
              ),
            ),
            SizedBox(width: labelGap),
            SlIcon(
              SurgeIcons.expand,
              size: iconSize,
              color: surge.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
