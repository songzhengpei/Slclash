import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Blend, Hct;

export '../../theme/typography/surge_typography.dart';

part 'surge_palette.dart';
part 'surge_controls.dart';

abstract final class SurgeDurations {
  static const press = Duration(milliseconds: 85);
  static const release = Duration(milliseconds: 140);
  static const selection = Duration(milliseconds: 160);
  static const slide = Duration(milliseconds: 220);
  static const page = Duration(milliseconds: 300);
  static const pageMax = Duration(milliseconds: 340);
  static const glass = Duration(milliseconds: 500);
}

enum SurgeColorFamily { grayBlack, blueWhite, dynamicColor }

Color surgeSelectionAccent(Color text, Color primary, Brightness brightness) =>
    Color.lerp(text, primary, brightness == Brightness.dark ? .5 : .65)!;

/// Correct against the final opaque surface, after any glass or tint has
/// been composited. Compare the rounded ink that will actually be painted.
Color readableSurgeInk(Color ink, Color surface, {double minimum = 4.5}) {
  final base = surface.computeLuminance() + 0.05;
  final end = base / .05 > 1.05 / base ? Colors.black : Colors.white;
  final opaque = Color(ink.toARGB32() | 0xFF000000);
  bool readable(Color value) {
    final ratio = (value.computeLuminance() + 0.05) / base;
    return ratio >= minimum || ratio <= 1 / minimum;
  }

  if (readable(opaque)) return opaque;
  // Find the smallest 5% step towards the higher-contrast endpoint.
  var low = 0;
  var high = 20;
  var best = end;
  while (high - low > 1) {
    final mid = (low + high) ~/ 2;
    final candidate = Color(Color.lerp(opaque, end, mid / 20)!.toARGB32());
    if (readable(candidate)) {
      best = candidate;
      high = mid;
    } else {
      low = mid;
    }
  }
  return best;
}

@immutable
class SurgeColors {
  const SurgeColors({
    required this.family,
    required this.brightness,
    required this.background,
    required this.card,
    required this.elevatedCard,
    required this.primary,
    required this.onPrimary,
    required this.green,
    required this.purple,
    required this.orange,
    required this.red,
    required this.textPrimary,
    required this.textSecondary,
    required this.separator,
    required this.fill,
    required this.selectedFill,
    required this.navBar,
    required this.navBorder,
    required this.shadow,
    required this.inactive,
    required this.inactiveVariant,
  });

  factory SurgeColors.fromColorScheme(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return SurgeColors(
      family: SurgeColorFamily.dynamicColor,
      brightness: scheme.brightness,
      background: dark ? scheme.surface : scheme.surfaceContainer,
      card: dark ? scheme.surfaceContainerLow : scheme.surfaceContainerLowest,
      elevatedCard: dark
          ? scheme.surfaceContainer
          : scheme.surfaceContainerLowest,
      primary: scheme.primary,
      onPrimary: scheme.onPrimary,
      green: dark ? const Color(0xFF30D158) : const Color(0xFF34C759),
      purple: dark ? const Color(0xFFBF5AF2) : const Color(0xFFAF52DE),
      orange: dark ? const Color(0xFFFF9F0A) : const Color(0xFFFF9500),
      red: dark ? const Color(0xFFFF453A) : scheme.error,
      textPrimary: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
      separator: scheme.outlineVariant,
      fill: scheme.surfaceContainerHighest,
      selectedFill: dark
          ? scheme.surfaceContainerHigh
          : scheme.surfaceContainer,
      navBar: dark
          ? scheme.surfaceContainer.withValues(alpha: 0.92)
          : scheme.surfaceContainerLowest.withValues(alpha: 0.94),
      navBorder: scheme.outlineVariant.withValues(alpha: dark ? 0.36 : 0.55),
      shadow: Colors.black.withValues(alpha: dark ? 0.42 : 0.08),
      inactive: dark ? const Color(0xFF777A7F) : const Color(0xFF858681),
      inactiveVariant: dark ? const Color(0xFF9B9EA3) : const Color(0xFFA5A6A1),
    );
  }

  final SurgeColorFamily family;
  final Brightness brightness;
  final Color background;
  final Color card;
  final Color elevatedCard;
  final Color primary;
  final Color onPrimary;
  final Color green;
  final Color purple;
  final Color orange;
  final Color red;
  final Color textPrimary;
  final Color textSecondary;
  final Color separator;
  final Color fill;
  final Color selectedFill;
  final Color navBar;
  final Color navBorder;
  final Color shadow;
  final Color inactive;
  final Color inactiveVariant;

  SurgeColors copyWith({
    Color? background,
    Color? card,
    Color? elevatedCard,
    Color? primary,
    Color? onPrimary,
    Color? green,
    Color? purple,
    Color? orange,
    Color? red,
    Color? textPrimary,
    Color? textSecondary,
    Color? separator,
    Color? fill,
    Color? selectedFill,
    Color? navBar,
    Color? navBorder,
    Color? shadow,
    Color? inactive,
    Color? inactiveVariant,
  }) {
    return SurgeColors(
      family: family,
      brightness: brightness,
      background: background ?? this.background,
      card: card ?? this.card,
      elevatedCard: elevatedCard ?? this.elevatedCard,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      green: green ?? this.green,
      purple: purple ?? this.purple,
      orange: orange ?? this.orange,
      red: red ?? this.red,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      separator: separator ?? this.separator,
      fill: fill ?? this.fill,
      selectedFill: selectedFill ?? this.selectedFill,
      navBar: navBar ?? this.navBar,
      navBorder: navBorder ?? this.navBorder,
      shadow: shadow ?? this.shadow,
      inactive: inactive ?? this.inactive,
      inactiveVariant: inactiveVariant ?? this.inactiveVariant,
    );
  }

  static SurgeColors lerp(SurgeColors a, SurgeColors b, double t) {
    return SurgeColors(
      family: t < 0.5 ? a.family : b.family,
      brightness: t < 0.5 ? a.brightness : b.brightness,
      background: Color.lerp(a.background, b.background, t)!,
      card: Color.lerp(a.card, b.card, t)!,
      elevatedCard: Color.lerp(a.elevatedCard, b.elevatedCard, t)!,
      primary: Color.lerp(a.primary, b.primary, t)!,
      onPrimary: Color.lerp(a.onPrimary, b.onPrimary, t)!,
      green: Color.lerp(a.green, b.green, t)!,
      purple: Color.lerp(a.purple, b.purple, t)!,
      orange: Color.lerp(a.orange, b.orange, t)!,
      red: Color.lerp(a.red, b.red, t)!,
      textPrimary: Color.lerp(a.textPrimary, b.textPrimary, t)!,
      textSecondary: Color.lerp(a.textSecondary, b.textSecondary, t)!,
      separator: Color.lerp(a.separator, b.separator, t)!,
      fill: Color.lerp(a.fill, b.fill, t)!,
      selectedFill: Color.lerp(a.selectedFill, b.selectedFill, t)!,
      navBar: Color.lerp(a.navBar, b.navBar, t)!,
      navBorder: Color.lerp(a.navBorder, b.navBorder, t)!,
      shadow: Color.lerp(a.shadow, b.shadow, t)!,
      inactive: Color.lerp(a.inactive, b.inactive, t)!,
      inactiveVariant: Color.lerp(a.inactiveVariant, b.inactiveVariant, t)!,
    );
  }
}

@immutable
class SurgeRadii {
  const SurgeRadii({
    required this.card,
    required this.smallCard,
    required this.list,
    required this.menuRow,
    required this.input,
    required this.metric,
    required this.chart,
    required this.compact,
    required this.segmentedIndicator,
    required this.button,
  });

  factory SurgeRadii.regular() {
    return const SurgeRadii(
      card: 18,
      smallCard: 14,
      list: 16,
      menuRow: 12,
      input: 10,
      metric: 10,
      chart: 4,
      compact: 8,
      segmentedIndicator: 13,
      button: 999,
    );
  }

  final double card;
  final double smallCard;
  final double list;
  final double menuRow;
  final double input;
  final double metric;
  final double chart;
  final double compact;
  final double segmentedIndicator;
  final double button;

  SurgeRadii copyWith({
    double? card,
    double? smallCard,
    double? list,
    double? menuRow,
    double? input,
    double? metric,
    double? chart,
    double? compact,
    double? segmentedIndicator,
    double? button,
  }) {
    return SurgeRadii(
      card: card ?? this.card,
      smallCard: smallCard ?? this.smallCard,
      list: list ?? this.list,
      menuRow: menuRow ?? this.menuRow,
      input: input ?? this.input,
      metric: metric ?? this.metric,
      chart: chart ?? this.chart,
      compact: compact ?? this.compact,
      segmentedIndicator: segmentedIndicator ?? this.segmentedIndicator,
      button: button ?? this.button,
    );
  }

  static SurgeRadii lerp(SurgeRadii a, SurgeRadii b, double t) {
    return SurgeRadii(
      card: lerpDouble(a.card, b.card, t),
      smallCard: lerpDouble(a.smallCard, b.smallCard, t),
      list: lerpDouble(a.list, b.list, t),
      menuRow: lerpDouble(a.menuRow, b.menuRow, t),
      input: lerpDouble(a.input, b.input, t),
      metric: lerpDouble(a.metric, b.metric, t),
      chart: lerpDouble(a.chart, b.chart, t),
      compact: lerpDouble(a.compact, b.compact, t),
      segmentedIndicator: lerpDouble(
        a.segmentedIndicator,
        b.segmentedIndicator,
        t,
      ),
      button: lerpDouble(a.button, b.button, t),
    );
  }
}

@immutable
class SurgeSpacing {
  const SurgeSpacing({
    required this.pagePadding,
    required this.sectionSpacing,
    required this.cardPadding,
    required this.compactPadding,
    required this.hairline,
  });

  factory SurgeSpacing.regular() {
    return const SurgeSpacing(
      pagePadding: 16,
      sectionSpacing: 20,
      cardPadding: 16,
      compactPadding: 12,
      hairline: 0.5,
    );
  }

  final double pagePadding;
  final double sectionSpacing;
  final double cardPadding;
  final double compactPadding;
  final double hairline;

  SurgeSpacing copyWith({
    double? pagePadding,
    double? sectionSpacing,
    double? cardPadding,
    double? compactPadding,
    double? hairline,
  }) {
    return SurgeSpacing(
      pagePadding: pagePadding ?? this.pagePadding,
      sectionSpacing: sectionSpacing ?? this.sectionSpacing,
      cardPadding: cardPadding ?? this.cardPadding,
      compactPadding: compactPadding ?? this.compactPadding,
      hairline: hairline ?? this.hairline,
    );
  }

  static SurgeSpacing lerp(SurgeSpacing a, SurgeSpacing b, double t) {
    return SurgeSpacing(
      pagePadding: lerpDouble(a.pagePadding, b.pagePadding, t),
      sectionSpacing: lerpDouble(a.sectionSpacing, b.sectionSpacing, t),
      cardPadding: lerpDouble(a.cardPadding, b.cardPadding, t),
      compactPadding: lerpDouble(a.compactPadding, b.compactPadding, t),
      hairline: lerpDouble(a.hairline, b.hairline, t),
    );
  }
}
