part of 'surge_bottom_nav.dart';

Color _contrastingInk(Color surface) =>
    surface.computeLuminance() > 0.179 ? Colors.black : Colors.white;

class _BasePalette {
  _BasePalette(
    SurgeTheme surge,
    Color surface, {
    required bool dark,
    required bool lightGlass,
  }) : secondary = _against(surge.textSecondary, surface, 4.5) {
    final accent = Color.lerp(
      surge.textPrimary,
      surge.primary,
      dark ? 0.5 : 0.65,
    )!;
    // Keep the film cool and independent of text ink. Only cool primaries
    // contribute a little of their hue to the translucent surface.
    final primary = surge.primary;
    final cool = (primary.b - primary.r).clamp(0.0, 1.0);
    final film = Color.lerp(
      Color(dark ? 0xFFAABED1 : 0xFF849BB3),
      primary,
      cool * .4,
    )!;
    // The lens shares the blurred base. Keep the mark legible even
    // when a featureless dark list scrolls under it.
    fill = film.withValues(alpha: dark ? .16 : (lightGlass ? .072 : .09));
    final background = Color.alphaBlend(fill, surface);
    onFill = Color(_against(accent, background, 5.5).toARGB32());
  }

  late final Color fill;
  late final Color onFill;
  final Color secondary;

  // Leave some headroom for the changing pixels under the translucent base.
  // Preserve the original theme color whenever it already has enough contrast.
  static Color _against(Color color, Color surface, double minimum) {
    final base = surface.computeLuminance() + 0.05;
    final ink = _contrastingInk(surface);
    final opaque = color.withValues(alpha: 1);
    for (var step = 0; step < 20; step++) {
      final candidate = step == 0
          ? opaque
          : Color.lerp(opaque, ink, step / 20)!;
      final ratio = (candidate.computeLuminance() + 0.05) / base;
      if (ratio >= minimum || ratio <= 1 / minimum) return candidate;
    }
    return ink;
  }
}

const _baseContentSize = Size(70, 46);
const _baseSelection = Size(80, 50);
const _baseMarkRadius = BorderRadius.all(Radius.circular(22));

Widget _baseContent(
  BuildContext context,
  SurgeBottomNavItem item,
  bool selected,
  _BasePalette palette, {
  bool inverted = false,
}) {
  final iconColor = selected || inverted ? palette.onFill : palette.secondary;
  final style = !selected
      ? context.typography.navigationLabel
      : context.typography.selectedNavigationLabel;
  final content = SizedBox(
    width: _baseContentSize.width,
    height: _baseContentSize.height,
    child: Stack(
      alignment: Alignment.topCenter,
      children: [
        Positioned(
          top: 2,
          width: 32,
          height: 27,
          child: DecoratedBox(
            decoration: const BoxDecoration(),
            child: Center(
              child: SlIcon(
                selected ? item.icon : item.iconOutlined,
                color: iconColor,
                size: SurgeIconSize.navigation,
                duotone: false,
              ),
            ),
          ),
        ),
        Positioned(
          top: 27.5,
          height: 15,
          left: 3,
          right: 3,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              item.label,
              maxLines: 1,
              style: style.copyWith(
                decoration: TextDecoration.none,
                color: iconColor,
              ),
            ),
          ),
        ),
      ],
    ),
  );
  return Center(child: content);
}
