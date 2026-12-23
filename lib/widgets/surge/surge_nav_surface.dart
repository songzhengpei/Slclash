part of 'surge_bottom_nav.dart';

const _sigma = 9.0;
const _fadeHeight = 12.0;

LinearGradient _baseGradient(
  Color color,
  SurgeTheme surge,
  bool dark, {
  required bool glass,
  required bool lightGlass,
  required double height,
}) {
  final tint = Color.lerp(color, surge.fill, dark ? 0.28 : 0.35)!;
  final alpha = lightGlass
      ? SurgeGlass.navigationTint(dark)
      : glass
      ? (dark ? 0.76 : 0.72)
      : 1.0;
  final highlight = glass ? (dark ? 0.018 : 0.18) : 0.0;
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
  required NavFinish finish,
  required NavShape shape,
  required SurgeTheme surge,
  required Color color,
  required bool isDark,
  required Widget child,
}) {
  final screen = MediaQuery.sizeOf(context).width;
  final base = shape == NavShape.base;
  final glass = finish == NavFinish.glass;
  final inset = base ? 0.0 : SurgeBottomNavLayout.horizontalInset;
  final radius = base
      ? const BorderRadius.vertical(top: Radius.circular(22))
      : BorderRadius.circular(26);
  final safe = MediaQuery.viewPaddingOf(context).bottom;
  final bottom = base
      ? math.max(9.0, safe)
      : SurgeBottomNavLayout.navBottomInsetFor(safe);
  final width = math.max(screen - inset * 2, 0.0);
  final baseGlass = base && glass;
  final lightGlass = glass04 && baseGlass;
  final surfaceHeight = SurgeBottomNavLayout.height + (base ? bottom : 0);
  final border = Border.all(
    color: surge.separator,
    width: surge.spacing.hairline,
  );
  final shadows = [
    BoxShadow(
      color: surge.shadow.withValues(alpha: glass ? 0.08 : 0.14),
      blurRadius: 4,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: surge.shadow.withValues(alpha: glass ? 0.045 : 0.06),
      blurRadius: glass ? 7 : 8,
      offset: const Offset(0, 3),
    ),
  ];

  // Full-width materials also cover the system inset. Keep that paint layer
  // independent of hit testing, especially below the navigation targets.
  final body = base ? const SizedBox.expand() : child;
  Widget content = body;
  if (glass || base) {
    final tint = color.withValues(alpha: isDark ? 0.68 : 0.65);
    content = DecoratedBox(
      decoration: BoxDecoration(
        gradient: base
            ? _baseGradient(
                color,
                surge,
                isDark,
                glass: glass,
                lightGlass: lightGlass,
                height: surfaceHeight,
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: isDark ? 0.065 : 0.26),
                    tint,
                  ),
                  tint,
                  Color.alphaBlend(
                    Colors.black.withValues(alpha: isDark ? 0.06 : 0.035),
                    tint,
                  ),
                ],
              ),
      ),
      child: body,
    );
    if (glass) {
      final sigma = baseGlass ? 12.0 : _sigma;
      content = BackdropFilter(
        filter: lightGlass
            ? SurgeGlass.filter
            : ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: content,
      );
    }
    if (!base) {
      content = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: border,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: isDark ? 0.19 : 0.82),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [0, 0.045],
          ),
        ),
        child: content,
      );
    }
  }
  final bar = base
      ? SizedBox(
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
        )
      : Padding(
          padding: EdgeInsets.fromLTRB(inset, 0, inset, bottom),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: width,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: glass ? null : color,
                  borderRadius: radius,
                  border: glass ? null : border,
                  boxShadow: shadows,
                ),
                child: ClipRRect(borderRadius: radius, child: content),
              ),
            ),
          ),
        );
  if (finish == NavFinish.original && shape == NavShape.original) return bar;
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
              glass ? width : 0,
              surfaceHeight,
              radius,
              fadeEnd: _fadeHeight - (base ? 4.5 : 2),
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
