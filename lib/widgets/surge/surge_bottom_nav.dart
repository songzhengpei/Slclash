import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'surge_glass.dart';
import 'surge_motion.dart';
import 'surge_nav_lab.dart';
import 'surge_nav_lens.dart';
import 'surge_nav_shape.dart';
import 'surge_nav_shape_scope.dart';
import 'surge_selection_lens.dart';
import 'surge_theme_extension.dart';

part 'surge_nav_base_items.dart';
part 'surge_nav_base_motion.dart';
part 'surge_nav_surface.dart';

class SurgeBottomNavLayout {
  const SurgeBottomNavLayout._();

  static const double height = 56;
  static const double horizontalInset = 21;
  static const double noGestureBottomInset = 12;
  static const double contentGap = 9;

  static double navBottomInset(BuildContext context) {
    return navBottomInsetFor(MediaQuery.viewPaddingOf(context).bottom);
  }

  static double mainPageBottomPadding(BuildContext context) {
    return mainPageBottomPaddingFor(MediaQuery.viewPaddingOf(context).bottom);
  }

  @visibleForTesting
  static double navBottomInsetFor(double viewPaddingBottom) {
    if (viewPaddingBottom <= 0) {
      return noGestureBottomInset;
    }
    return viewPaddingBottom;
  }

  @visibleForTesting
  static double mainPageBottomPaddingFor(double viewPaddingBottom) {
    return navBottomInsetFor(viewPaddingBottom) + height + contentGap;
  }
}

@immutable
class SurgeBottomNavItem {
  const SurgeBottomNavItem({
    required this.icon,
    required this.iconOutlined,
    required this.label,
  });

  final IconData icon;
  final IconData iconOutlined;
  final String label;
}

class SurgeBottomNav extends StatelessWidget {
  const SurgeBottomNav({
    super.key,
    required this.currentIndex,
    required this.items,
    required this.onTap,
    this.pageProgress,
  });

  final int currentIndex;
  final List<SurgeBottomNavItem> items;
  final ValueChanged<int> onTap;
  final ValueListenable<double?>? pageProgress;

  @override
  Widget build(BuildContext context) {
    if (navLabEnabled) {
      return SurgeNavLab(childBuilder: _buildBar);
    }
    return _buildBar(
      context,
      navFinishEnabled ? NavFinish.glass : NavFinish.original,
    );
  }

  @visibleForTesting
  Widget buildForFinish(
    BuildContext context,
    NavFinish finish, {
    bool glass04 = SurgeGlass.enabled,
  }) => _buildBar(context, finish, glass04: glass04);

  Widget _buildBar(
    BuildContext context,
    NavFinish finish, {
    bool glass04 = SurgeGlass.enabled,
  }) {
    final surge = SurgeTheme.of(context);
    final shape = NavShapeScope.of(context);
    final navSurface = Color.alphaBlend(surge.navBar, surge.background);
    final isDark =
        ThemeData.estimateBrightnessForColor(navSurface) == Brightness.dark;
    final polished =
        finish == NavFinish.frost ||
        finish == NavFinish.glass ||
        finish == NavFinish.lens;
    final selectedSurface = Color.alphaBlend(
      surge.textPrimary.withValues(
        alpha: polished ? (isDark ? 0.13 : 0.115) : 0.065,
      ),
      navSurface,
    );
    final selectedBorder = surge.textPrimary.withValues(
      alpha: polished ? 0.14 : 0.10,
    );

    final palette = switch (shape) {
      NavShape.base => _BasePalette(
        surge,
        navSurface,
        dark: isDark,
        lightGlass: glass04 && finish == NavFinish.glass,
      ),
      NavShape.beacon => _BasePalette.beacon(surge, navSurface),
      _ => null,
    };
    Widget destinations({bool moving = false}) => Row(
      children: [
        for (var index = 0; index < items.length; index++)
          Expanded(
            child: _SurgeBottomNavTile(
              shape: shape,
              palette: palette,
              item: items[index],
              selected: index == currentIndex,
              moving: moving,
              onTap: () => onTap(index),
            ),
          ),
      ],
    );

    return _navSurface(
      context,
      glass04: glass04,
      finish: finish,
      shape: shape,
      count: items.length,
      polished: polished,
      color: navSurface,
      isDark: isDark,
      surge: surge,
      child: SizedBox(
        height: shape.barHeight,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: shape.innerInset),
          child: shape == NavShape.base && items.isNotEmpty
              ? _movingBase(
                  context,
                  index: currentIndex,
                  pageProgress: pageProgress,
                  items: items,
                  palette: palette!,
                  dark: isDark,
                  lens: glass04 && finish == NavFinish.glass,
                  resting: destinations(),
                  moving: destinations(moving: true),
                )
              : shape.hasBase
              ? destinations()
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final itemWidth = constraints.maxWidth / items.length;
                    final indicatorWidth = switch (shape) {
                      NavShape.dock => math.min(56.0, itemWidth),
                      NavShape.integrated => math.min(72.0, itemWidth),
                      _ => itemWidth,
                    };
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AnimatedPositioned(
                          left:
                              itemWidth * currentIndex +
                              (itemWidth - indicatorWidth) / 2,
                          top: shape == NavShape.integrated ? 4 : 5,
                          bottom: switch (shape) {
                            NavShape.dock => 23,
                            NavShape.integrated => 4,
                            _ => 5,
                          },
                          width: indicatorWidth,
                          duration: SurgeMotion.container,
                          curve: SurgeMotion.stateCurve,
                          child:
                              shape == NavShape.integrated ||
                                  shape == NavShape.dock
                              ? _navHighlight(shape, surge, isDark)
                              : Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned.fill(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: selectedSurface,
                                          borderRadius: BorderRadius.circular(
                                            shape == NavShape.floating
                                                ? 22
                                                : 21,
                                          ),
                                          border: Border.all(
                                            color: selectedBorder,
                                            width: 0.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (!isDark)
                                      Positioned(
                                        left: 14,
                                        right: 14,
                                        top: 1,
                                        height: 1,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                Colors.white.withValues(
                                                  alpha: 0.14,
                                                ),
                                                Colors.white.withValues(
                                                  alpha: 0.0,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                        destinations(),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _SurgeBottomNavTile extends StatelessWidget {
  const _SurgeBottomNavTile({
    required this.shape,
    required this.palette,
    required this.item,
    required this.selected,
    required this.moving,
    required this.onTap,
  });

  final NavShape shape;
  final _BasePalette? palette;
  final SurgeBottomNavItem item;
  final bool selected;
  final bool moving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = palette;
    final tile = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(21),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: colors == null
            ? _standardContent(context)
            : _baseContent(context, item, selected && !moving, shape, colors),
      ),
    );
    return colors == null ? tile : Semantics(selected: selected, child: tile);
  }

  Widget _standardContent(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final color = selected ? surge.primary : surge.textSecondary;
    final iconData = selected ? item.icon : item.iconOutlined;
    final compact = shape != NavShape.original;
    final label = Text(
      item.label,
      maxLines: compact ? 1 : 2,
      textAlign: TextAlign.center,
      style:
          (selected
                  ? context.typography.selectedNavigationLabel
                  : context.typography.navigationLabel)
              .copyWith(color: color),
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SlIcon(
            iconData,
            color: color,
            size: SurgeIconSize.navigation,
            duotone: false,
          ),
          SizedBox(height: compact ? 3 : 5),
          if (compact)
            SizedBox(
              height: 15,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: FittedBox(fit: BoxFit.scaleDown, child: label),
              ),
            )
          else
            label,
        ],
      ),
    );
  }
}
