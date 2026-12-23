import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'surge_glass.dart';
import 'surge_motion.dart';
import 'surge_selection_lens.dart';
import 'surge_theme_extension.dart';

part 'surge_nav_base_items.dart';
part 'surge_nav_base_motion.dart';
part 'surge_nav_surface.dart';

class SurgeBottomNavLayout {
  const SurgeBottomNavLayout._();

  static const double height = 56;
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
    this.glass04 = SurgeGlass.enabled,
  });

  final int currentIndex;
  final List<SurgeBottomNavItem> items;
  final ValueChanged<int> onTap;
  final ValueListenable<double?>? pageProgress;
  final bool glass04;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final navSurface = Color.alphaBlend(surge.navBar, surge.background);
    final isDark =
        ThemeData.estimateBrightnessForColor(navSurface) == Brightness.dark;
    final palette = _BasePalette(
      surge,
      navSurface,
      dark: isDark,
      lightGlass: glass04,
    );
    Widget destinations({bool moving = false}) => Row(
      children: [
        for (var index = 0; index < items.length; index++)
          Expanded(
            child: _SurgeBottomNavTile(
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
      color: navSurface,
      isDark: isDark,
      surge: surge,
      child: SizedBox(
        height: SurgeBottomNavLayout.height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: items.isNotEmpty
              ? _movingBase(
                  context,
                  index: currentIndex,
                  pageProgress: pageProgress,
                  items: items,
                  palette: palette,
                  dark: isDark,
                  lens: glass04,
                  resting: destinations(),
                  moving: destinations(moving: true),
                )
              : destinations(),
        ),
      ),
    );
  }
}

class _SurgeBottomNavTile extends StatelessWidget {
  const _SurgeBottomNavTile({
    required this.palette,
    required this.item,
    required this.selected,
    required this.moving,
    required this.onTap,
  });

  final _BasePalette palette;
  final SurgeBottomNavItem item;
  final bool selected;
  final bool moving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
        child: _baseContent(context, item, selected && !moving, palette),
      ),
    );
    return Semantics(selected: selected, child: tile);
  }
}
