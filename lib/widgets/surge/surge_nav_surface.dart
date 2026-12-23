part of 'surge_bottom_nav.dart';

const _fadeHeight = 12.0;

LinearGradient _baseGradient(
  Color color,
  SurgeTheme surge,
  bool dark, {
  required bool lightGlass,
  required double height,
}) {
  final tint = Color.lerp(color, surge.fill, dark ? 0.28 : 0.35)!;
  final alpha = lightGlass
      ? SurgeGlass.navigationTint(dark)
      : (dark ? 0.76 : 0.72);
  final highlight = dark ? 0.018 : 0.18;
  final top = Color.alphaBlend(
    Colors.white.withValues(alpha: highlight),
    tint.withValues(alpha: lightGlass ? SurgeGlass.tint(dark) : alpha),
  );
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      if (lightGlass)
        Color.alphaBlend(
          Colors.white.withValues(alpha: dark ? .145 : .19),
          top,
        ),
      top,
      tint.withValues(alpha: alpha),
      Color.lerp(tint, color, 0.35)!,
    ],
    stops: [0, if (lightGlass) 4 / height, 0.55, 1],
  );
}

// An open stroke keeps the two shoulders continuous without drawing side
// rails or a second divider across the system inset.
class _NavShoulder extends CustomPainter {
  const _NavShoulder(this.radius, this.edge, this.shadow, this.width);

  final Radius radius;
  final Color edge;
  final Color shadow;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final half = width / 2;
    final top = _fadeHeight + half;
    final r = math.min(radius.x - half, size.width / 2 - half);
    if (r <= 0) return;
    final curve = Radius.circular(r);
    final path = Path()
      ..moveTo(half, top + r)
      ..arcToPoint(Offset(half + r, top), radius: curve)
      ..lineTo(size.width - half - r, top)
      ..arcToPoint(Offset(size.width - half, top + r), radius: curve);
    canvas.drawPath(
      path.shift(const Offset(0, -0.65)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = shadow
        ..strokeWidth = 2
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = edge
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_NavShoulder oldDelegate) =>
      radius != oldDelegate.radius ||
      edge != oldDelegate.edge ||
      shadow != oldDelegate.shadow ||
      width != oldDelegate.width;
}

Widget _navSurface(
  BuildContext context, {
  required bool glass04,
  required SurgeTheme surge,
  required Color color,
  required bool isDark,
  required Widget child,
}) {
  final screen = MediaQuery.sizeOf(context).width;
  const radius = BorderRadius.vertical(top: Radius.circular(22));
  final safe = MediaQuery.viewPaddingOf(context).bottom;
  final bottom = math.max(9.0, safe);
  final width = math.max(screen, 0.0);
  final surfaceHeight = SurgeBottomNavLayout.height + bottom;
  final content = BackdropFilter(
    filter: glass04
        ? SurgeGlass.filter
        : ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: _baseGradient(
          color,
          surge,
          isDark,
          lightGlass: glass04,
          height: surfaceHeight,
        ),
      ),
      child: const SizedBox.expand(),
    ),
  );
  final bar = SizedBox(
    height: surfaceHeight,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: -_fadeHeight,
          child: CustomPaint(
            foregroundPainter: _NavShoulder(
              radius.topLeft,
              surge.separator,
              surge.shadow.withValues(alpha: isDark ? 0.18 : 0.075),
              surge.spacing.hairline,
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: _fadeHeight),
              child: IgnorePointer(
                child: ClipRRect(borderRadius: radius, child: content),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: (bottom - safe) / 2),
          child: child,
        ),
      ],
    ),
  );
  return Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: _fadeHeight + SurgeBottomNavLayout.height + bottom,
        child: IgnorePointer(
          child: CustomPaint(
            painter: _NavFade(
              surge.background,
              width,
              surfaceHeight,
              radius,
              fadeEnd: _fadeHeight - 4.5,
            ),
          ),
        ),
      ),
      bar,
    ],
  );
}

class _NavFade extends CustomPainter {
  const _NavFade(
    this.background,
    this.holeWidth,
    this.holeHeight,
    this.radius, {
    required this.fadeEnd,
  });

  final Color background;
  final double holeWidth;
  final double holeHeight;
  final BorderRadius radius;
  final double fadeEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRect(Offset.zero & size);
    if (holeWidth > 0) {
      // Leave real page pixels behind the filter. Overlap the rim to avoid seams.
      final rect = Rect.fromLTWH(
        (size.width - holeWidth) / 2,
        _fadeHeight,
        holeWidth,
        holeHeight,
      );
      path
        ..fillType = PathFillType.evenOdd
        ..addRRect(
          radius.toRRect(rect).deflate(radius == BorderRadius.zero ? 0 : 0.7),
        );
    }
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, fadeEnd),
        [
          background.withValues(alpha: 0),
          background.withValues(alpha: 0.35),
          background,
        ],
        const [0, 0.46, 1],
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_NavFade oldDelegate) =>
      oldDelegate.background != background ||
      oldDelegate.holeWidth != holeWidth ||
      oldDelegate.holeHeight != holeHeight ||
      oldDelegate.radius != radius ||
      oldDelegate.fadeEnd != fadeEnd;
}
