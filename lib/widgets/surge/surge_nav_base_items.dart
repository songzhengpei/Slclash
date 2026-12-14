part of 'surge_bottom_nav.dart';

Color _contrastingInk(Color surface) =>
    surface.computeLuminance() > 0.179 ? Colors.black : Colors.white;

class _BasePalette {
  _BasePalette(SurgeTheme surge, Color surface)
    : fill = _against(surge.primary, surface, 4),
      label = _against(surge.textPrimary, surface, 5),
      secondary = _against(surge.textSecondary, surface, 4.5);

  final Color fill;
  late final Color onFill = _contrastingInk(fill);
  final Color label;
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

const _baseSelection = Size(70, 46);

Widget _baseContent(
  BuildContext context,
  SurgeBottomNavItem item,
  bool selected,
  NavShape shape,
  _BasePalette palette, {
  bool inverted = false,
}) {
  final beacon = shape == NavShape.beacon;
  final iconColor = selected || inverted ? palette.onFill : palette.secondary;
  final style = selected
      ? context.typography.selectedNavigationLabel
      : context.typography.navigationLabel;
  final mark = BoxDecoration(
    color: palette.fill,
    borderRadius: BorderRadius.circular(beacon ? 9 : 16),
  );
  final content = SizedBox(
    width: beacon ? 74 : _baseSelection.width,
    height: _baseSelection.height,
    child: Stack(
      alignment: Alignment.topCenter,
      children: [
        Positioned(
          top: beacon ? 1 : 2,
          width: 32,
          height: 27,
          child: DecoratedBox(
            decoration: selected && beacon ? mark : const BoxDecoration(),
            child: Center(
              child: Icon(
                selected ? item.icon : item.iconOutlined,
                color: iconColor,
                size: SurgeIconSize.navigation,
              ),
            ),
          ),
        ),
        Positioned(
          top: beacon ? 29 : 27.5,
          height: 15,
          left: beacon ? 5 : 3,
          right: beacon ? 5 : 3,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              item.label,
              maxLines: 1,
              style: style.copyWith(
                decoration: beacon ? style.decoration : TextDecoration.none,
                color: selected && beacon ? palette.label : iconColor,
                fontWeight: selected && beacon
                    ? FontWeight.w700
                    : style.fontWeight,
              ),
            ),
          ),
        ),
      ],
    ),
  );
  if (!beacon) return Center(child: content);
  return Stack(
    alignment: Alignment.center,
    fit: StackFit.expand,
    children: [
      if (selected && beacon)
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 32,
            height: 3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.fill,
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
          ),
        ),
      Center(
        child: selected
            ? TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.95, end: 1),
                duration: SurgeMotion.state,
                curve: SurgeMotion.stateCurve,
                builder: (_, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: content,
              )
            : content,
      ),
    ],
  );
}
