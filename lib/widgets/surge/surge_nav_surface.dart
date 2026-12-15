part of 'surge_bottom_nav.dart';

extension _NavGeometry on NavShape {
  bool get hasBase => this == NavShape.base || this == NavShape.beacon;
  bool get flush =>
      hasBase || this == NavShape.dock || this == NavShape.integrated;
  double get barHeight =>
      this == NavShape.floating ? 54 : SurgeBottomNavLayout.height;
  double get innerInset => switch (this) {
    NavShape.original => 10,
    NavShape.floating => 5,
    NavShape.dock => 12,
    NavShape.integrated => 18,
    NavShape.base || NavShape.beacon => 16,
  };
  BorderRadius get radius => switch (this) {
    NavShape.original => BorderRadius.circular(26),
    NavShape.floating => BorderRadius.circular(27),
    NavShape.base ||
    NavShape.beacon => const BorderRadius.vertical(top: Radius.circular(22)),
    _ => BorderRadius.zero,
  };
  double bottomInset(double safe) => switch (this) {
    NavShape.original => SurgeBottomNavLayout.navBottomInsetFor(safe),
    NavShape.floating => math.max(14.0, safe),
    NavShape.dock => math.max(8.0, safe),
    NavShape.integrated => math.max(10.0, safe),
    NavShape.base || NavShape.beacon => math.max(9.0, safe),
  };
}

Widget _navHighlight(NavShape shape, SurgeTheme surge, bool dark) {
  if (shape == NavShape.dock) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surge.primary.withValues(alpha: dark ? 0.21 : 0.13),
        borderRadius: BorderRadius.circular(14),
      ),
    );
  }
  final tint = Color.alphaBlend(
    surge.primary.withValues(alpha: dark ? 0.19 : 0.10),
    surge.card.withValues(alpha: 0.86),
  );
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.alphaBlend(
            Colors.white.withValues(alpha: dark ? 0.09 : 0.29),
            tint,
          ),
          tint,
        ],
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: dark ? 0.22 : 0.85),
        width: 0.7,
      ),
      boxShadow: [
        BoxShadow(
          color: surge.shadow.withValues(alpha: dark ? 0.18 : 0.11),
          blurRadius: 9,
          offset: const Offset(0, 3),
        ),
        BoxShadow(
          color: surge.primary.withValues(alpha: 0.08),
          blurRadius: 3,
          offset: const Offset(0, 1),
        ),
      ],
    ),
  );
}

const _sigma = 9.0;
const _fadeHeight = 12.0;

LinearGradient _baseGradient(
  Color color,
  SurgeTheme surge,
  bool dark,
  bool samples,
  bool polished, {
  required bool baseGlass,
  required bool lightGlass,
}) {
  final tint = Color.lerp(color, surge.fill, dark ? 0.28 : 0.35)!;
  final alpha = lightGlass
      ? SurgeGlass.navigationTint(dark)
      : baseGlass
      ? (dark ? 0.76 : 0.72)
      : (samples ? 0.85 : 1.0);
  final highlight = baseGlass
      ? (dark ? 0.018 : 0.18)
      : polished
      ? (dark ? 0.035 : 0.45)
      : 0.0;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color.alphaBlend(
        Colors.white.withValues(alpha: highlight),
        tint.withValues(alpha: lightGlass ? SurgeGlass.tint(dark) : alpha),
      ),
      tint.withValues(alpha: alpha),
      Color.lerp(tint, color, 0.35)!,
    ],
    stops: const [0, 0.55, 1],
  );
}

// An open stroke keeps the two shoulders continuous without drawing side
// rails or a second divider across the system inset.
class _NavShoulder extends CustomPainter {
  const _NavShoulder(
    this.radius,
    this.edge,
    this.shadow,
    this.width, {
    required this.lightShadow,
  });

  final Radius radius;
  final Color edge;
  final Color shadow;
  final double width;
  final bool lightShadow;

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
      path.shift(Offset(0, lightShadow ? -0.65 : -1)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = shadow
        ..strokeWidth = lightShadow ? 2 : 3
        ..maskFilter = ui.MaskFilter.blur(
          ui.BlurStyle.normal,
          lightShadow ? 2 : 3,
        ),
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
      lightShadow != oldDelegate.lightShadow ||
      width != oldDelegate.width;
}

Widget _navSurface(
  BuildContext context, {
  required bool glass04,
  required NavFinish finish,
  required NavShape shape,
  required int count,
  required bool polished,
  required SurgeTheme surge,
  required Color color,
  required bool isDark,
  required Widget child,
}) {
  final screen = MediaQuery.sizeOf(context).width;
  final inset = switch (shape) {
    NavShape.original => SurgeBottomNavLayout.horizontalInset,
    NavShape.floating =>
      ((screen - count * 64 - 2 * shape.innerInset) / 2)
          .clamp(0.0, 38.0)
          .toDouble(),
    _ => 0.0,
  };
  final safe = MediaQuery.viewPaddingOf(context).bottom;
  final bottom = shape.bottomInset(safe);
  final width = math.max(screen - inset * 2, 0.0);
  final integrated = shape == NavShape.integrated;
  final floating = shape == NavShape.floating;
  final baseGlass = shape == NavShape.base && finish == NavFinish.glass;
  final lightGlass = glass04 && baseGlass;
  final surfaceHeight = shape.barHeight + (shape.flush ? bottom : 0);
  final samples =
      finish == NavFinish.gaussian ||
      finish == NavFinish.glass ||
      finish == NavFinish.lens;
  final border = shape == NavShape.dock
      ? Border(
          top: BorderSide(
            color: surge.separator,
            width: surge.spacing.hairline,
          ),
        )
      : Border.all(color: surge.separator, width: surge.spacing.hairline);
  final shadows = [
    BoxShadow(
      color: surge.shadow.withValues(alpha: polished ? 0.08 : 0.14),
      blurRadius: 4,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: surge.shadow.withValues(alpha: polished ? 0.045 : 0.06),
      blurRadius: floating ? 14 : (polished ? 7 : 8),
      offset: Offset(0, floating ? 6 : 3),
    ),
  ];

  // Full-width materials also cover the system inset. Keep that paint layer
  // independent of hit testing, especially below the navigation targets.
  final body = shape.flush ? const SizedBox.expand() : child;
  Widget content = body;
  if (samples || polished || shape.flush) {
    final base = samples
        ? color.withValues(alpha: isDark ? 0.68 : 0.65)
        : color;
    final middle = surge.background.withValues(alpha: samples ? 0.83 : 1);
    content = DecoratedBox(
      decoration: BoxDecoration(
        color: integrated || polished || shape.hasBase ? null : base,
        gradient: shape.hasBase
            ? _baseGradient(
                color,
                surge,
                isDark,
                samples,
                polished,
                baseGlass: baseGlass,
                lightGlass: lightGlass,
              )
            : integrated
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.24, 0.68, 1],
                colors: [
                  surge.background,
                  polished
                      ? Color.alphaBlend(
                          Colors.white.withValues(alpha: isDark ? 0.026 : 0.11),
                          middle,
                        )
                      : middle,
                  surge.background.withValues(alpha: samples ? 0.86 : 1),
                  surge.background,
                ],
              )
            : polished
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: isDark ? 0.065 : 0.26),
                    base,
                  ),
                  base,
                  Color.alphaBlend(
                    Colors.black.withValues(alpha: isDark ? 0.06 : 0.035),
                    base,
                  ),
                ],
              )
            : null,
      ),
      child: body,
    );
    if (samples) {
      final sigma = baseGlass ? 12.0 : _sigma;
      content = finish == NavFinish.lens
          ? SurgeNavLens(sigma: sigma, child: content)
          : BackdropFilter(
              filter: lightGlass
                  ? SurgeGlass.filter
                  : ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: content,
            );
    }
    if (!integrated && !shape.hasBase) {
      content = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: shape.flush ? null : shape.radius,
          border: border,
          gradient: polished && !shape.flush
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: isDark ? 0.19 : 0.82),
                    Colors.white.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.045],
                )
              : null,
        ),
        child: content,
      );
    }
  }
  final bar = shape.flush
      ? SizedBox(
          height: surfaceHeight,
          child: Stack(
            clipBehavior: shape.hasBase ? Clip.none : Clip.hardEdge,
            children: [
              if (shape.hasBase)
                Positioned.fill(
                  top: -_fadeHeight,
                  child: CustomPaint(
                    foregroundPainter: _NavShoulder(
                      shape.radius.topLeft,
                      surge.separator,
                      surge.shadow.withValues(
                        alpha: shape == NavShape.base
                            ? (isDark ? 0.18 : 0.075)
                            : (isDark ? 0.32 : 0.14),
                      ),
                      surge.spacing.hairline,
                      lightShadow: shape == NavShape.base,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(top: _fadeHeight),
                      child: IgnorePointer(
                        child: ClipRRect(
                          borderRadius: shape.radius,
                          child: content,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Positioned.fill(
                  child: IgnorePointer(child: ClipRect(child: content)),
                ),
              if (shape == NavShape.base)
                Padding(
                  padding: EdgeInsets.only(top: (bottom - safe) / 2),
                  child: child,
                )
              else
                child,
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
                  color: samples || polished ? null : color,
                  borderRadius: shape.radius,
                  border: samples || polished ? null : border,
                  boxShadow: shadows,
                ),
                child: ClipRRect(borderRadius: shape.radius, child: content),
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
        height: _fadeHeight + shape.barHeight + bottom,
        child: IgnorePointer(
          child: CustomPaint(
            painter: _NavFade(
              surge.background,
              samples ? width : 0,
              surfaceHeight,
              shape.radius,
              fadeEnd: _fadeHeight - (shape == NavShape.base ? 4.5 : 2),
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
