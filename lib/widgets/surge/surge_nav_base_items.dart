part of 'surge_bottom_nav.dart';

class _BasePalette {
  _BasePalette(SurgeTheme surge, Color surface, {required bool dark})
    : secondary = surge.readableInk(surge.textSecondary, surface) {
    // The dark base can be almost black, so give it a small positive
    // lightness step. A darkening film would disappear on OLED black.
    fill = dark
        ? const Color(0xffe1e6ec).withValues(alpha: .115)
        : const Color(0xff10151a).withValues(alpha: .105);
    // Use the least favourable reading plane the shader can produce.
    // On unsupported renderers the fallback bounds the backdrop contribution
    // to 9%, even if a contrasting row passes directly under the label.
    limit = dark ? 74 : 200;
    onFill = surge.selectionInk(Color.fromARGB(255, limit, limit, limit));
    fallback = (dark ? const Color(0xff353637) : const Color(0xffe1e2e3))
        .withValues(alpha: .91);
  }

  late final Color fill;
  late final Color fallback;
  late final int limit;
  late final Color onFill;
  final Color secondary;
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
