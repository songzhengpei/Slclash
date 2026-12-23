import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';

import 'dashboard_control_finish.dart';
import 'dashboard_control_surface.dart';
import 'dashboard_frosted_surface.dart';
import 'surge_glass.dart';
import 'surge_motion.dart';
import 'surge_pressable.dart';
import 'surge_selection_lens.dart';
import 'surge_theme_extension.dart';

@immutable
class SurgeSegmentedItem<T> {
  const SurgeSegmentedItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

class SurgeSegmentedControl<T> extends StatelessWidget {
  const SurgeSegmentedControl({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.height,
    this.padding = const EdgeInsets.all(3),
  });

  final T value;
  final List<SurgeSegmentedItem<T>> items;
  final ValueChanged<T> onChanged;
  final double? height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.circular(surge.radii.button);
    final height = this.height ?? surge.controls.segmentedHeight;

    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: surge.fill,
        borderRadius: radius,
        border: Border.all(color: surge.separator, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in items)
            Expanded(
              child: _SurgeSegment<T>(
                item: item,
                selected: item.value == value,
                onChanged: onChanged,
              ),
            ),
        ],
      ),
    );
  }
}

/// Sliding variant for dense dashboard controls. It keeps the same semantic
/// item model as [SurgeSegmentedControl] while preserving a moving selection
/// surface where that is part of the current visual language.
class SurgeSlidingSegmentedControl<T> extends StatelessWidget {
  const SurgeSlidingSegmentedControl({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.height,
    this.trackHeight,
    required this.padding,
    required this.backgroundColor,
    required this.selectedSurfaceColor,
    required this.selectedColor,
    required this.unselectedColor,
    required this.outerRadius,
    required this.selectedRadius,
    required this.labelStyle,
    this.selectedLabelStyle,
    this.indicatorDuration = SurgeMotion.container,
    this.textDuration = SurgeMotion.state,
    this.dashboardStyle = false,
    this.lightModeThumb = useR53,
    this.glass04 = SurgeGlass.enabled,
    this.finish,
  });

  final T value;
  final List<SurgeSegmentedItem<T>> items;
  final ValueChanged<T> onChanged;
  final double? height;

  /// Optional visual height. The full [height] remains tappable.
  final double? trackHeight;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final Color selectedSurfaceColor;
  final Color selectedColor;
  final Color unselectedColor;
  final double outerRadius;
  final double selectedRadius;
  final TextStyle labelStyle;
  final TextStyle? selectedLabelStyle;
  final Duration indicatorDuration;
  final Duration textDuration;
  final bool dashboardStyle;
  final bool lightModeThumb;
  final bool glass04;
  final DashboardControlFinish? finish;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = items.indexWhere((item) => item.value == value);
    final resolvedIndex = selectedIndex < 0 ? 0 : selectedIndex;
    if (dashboardStyle) {
      return buildDashboardFinish(
        finish,
        (style) => _buildDashboard(
          context,
          resolvedIndex,
          style == DashboardControlFinish.glass,
        ),
      );
    }
    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(outerRadius),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = constraints.maxWidth / items.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: indicatorDuration,
                curve: SurgeMotion.stateCurve,
                left: itemWidth * resolvedIndex,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selectedSurfaceColor,
                    borderRadius: BorderRadius.circular(selectedRadius),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in items)
                    Expanded(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => onChanged(item.value),
                          borderRadius: BorderRadius.circular(selectedRadius),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: textDuration,
                              curve: SurgeMotion.stateCurve,
                              style:
                                  (item.value == value
                                          ? selectedLabelStyle ?? labelStyle
                                          : labelStyle)
                                      .copyWith(
                                        color: item.value == value
                                            ? selectedColor
                                            : unselectedColor,
                                      ),
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDashboard(BuildContext context, int index, bool glass) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final surface = dark
        ? Color.lerp(
            Color.lerp(backgroundColor, theme.colorScheme.primary, .085),
            selectedColor,
            .06,
          )!
        : selectedSurfaceColor;
    final radius = BorderRadius.circular(selectedRadius);
    final direction = Directionality.of(context);
    final inset = padding.resolve(direction);
    final start = direction == TextDirection.ltr ? inset.left : inset.right;

    Widget glassThumb() {
      final base = !glass04
          ? surface
          : dark
          ? SurgeGlass.neutral(surface)
          : Colors.white;
      final thumb = DashboardControlSurface(
        base: base,
        radius: radius,
        thumb: true,
        lightModeThumb: lightModeThumb,
      );
      if (!glass04) return thumb;
      return SurgeSelectionLens(
        radius: selectedRadius,
        lightModeThumb: lightModeThumb,
        film: base.withValues(alpha: .76),
        dark: dark,
        child: thumb,
      );
    }

    // The thumb travels on a shorter track than the full-width hit slots.
    EdgeInsetsDirectional labelPadding(int slot) {
      final shift = start - (slot + .5) * inset.horizontal / items.length;
      return shift >= 0
          ? EdgeInsetsDirectional.only(start: 2 * shift)
          : EdgeInsetsDirectional.only(end: -2 * shift);
    }

    Widget track({required Widget child}) {
      final corners = BorderRadius.circular(outerRadius);
      if (glass) {
        return SizedBox(
          height: trackHeight ?? height,
          child: DashboardFrostedSurface(
            glass04: glass04,
            base: backgroundColor,
            radius: corners,
            track: true,
            child: child,
          ),
        );
      }
      return Container(
        height: trackHeight ?? height,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: corners,
        ),
        child: child,
      );
    }

    return SizedBox(
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Only the moving surface is inset. Each button owns its full slot.
          track(
            child: Padding(
              padding: padding,
              child: AnimatedAlign(
                alignment: AlignmentDirectional(
                  items.length > 1 ? 2 * index / (items.length - 1) - 1 : 0,
                  0,
                ),
                duration: reduceMotion ? Duration.zero : indicatorDuration,
                curve: SurgeMotion.stateCurve,
                child: FractionallySizedBox(
                  widthFactor: 1 / items.length,
                  heightFactor: 1,
                  child: glass
                      ? glassThumb()
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color.lerp(
                                  surface,
                                  Colors.white,
                                  dark ? .025 : .85,
                                )!,
                                Color.lerp(
                                  surface,
                                  Colors.black,
                                  dark ? .045 : .008,
                                )!,
                              ],
                            ),
                            border: Border.all(
                              color: selectedColor.withValues(
                                alpha: dark ? .10 : .06,
                              ),
                              width: .5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: dark ? .26 : .13,
                                ),
                                offset: const Offset(0, 1),
                                blurRadius: 2,
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (slot, item) in items.indexed)
                Expanded(
                  child: Semantics(
                    selected: item.value == value,
                    child: SurgePressable(
                      compact: true,
                      scaleFeedback: false,
                      overlayOpacity: .06,
                      borderRadius: radius,
                      onTap: () => onChanged(item.value),
                      child: Padding(
                        padding: labelPadding(slot),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: reduceMotion
                                ? Duration.zero
                                : textDuration,
                            curve: SurgeMotion.stateCurve,
                            style: item.value == value
                                ? (selectedLabelStyle ?? labelStyle).copyWith(
                                    color: selectedColor,
                                  )
                                : labelStyle.copyWith(
                                    color: dark
                                        ? Color.lerp(
                                            unselectedColor,
                                            selectedColor,
                                            .18,
                                          )
                                        : unselectedColor,
                                  ),
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SurgeSegment<T> extends StatelessWidget {
  const _SurgeSegment({
    required this.item,
    required this.selected,
    required this.onChanged,
  });

  final SurgeSegmentedItem<T> item;
  final bool selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final foreground = selected ? surge.primary : surge.textSecondary;

    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : SurgeMotion.reveal,
      curve: SurgeMotion.stateCurve,
      decoration: BoxDecoration(
        // Keep RGB fixed. Interpolating toward transparent black darkens
        // both thumbs midway through a light-theme selection change.
        color: surge.card.withValues(alpha: selected ? .92 : 0),
        borderRadius: BorderRadius.circular(surge.radii.button),
        border: Border.all(
          color: surge.separator.withValues(alpha: selected ? .72 : 0),
          width: surge.spacing.hairline,
        ),
      ),
      child: SurgePressable(
        onTap: () => onChanged(item.value),
        scaleFeedback: false,
        overlayFeedback: false,
        borderRadius: BorderRadius.circular(surge.radii.button),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.icon != null) ...[
                SlIcon(item.icon, duotone: false, color: foreground, size: 15),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: context.typography.controlLabel.copyWith(
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
