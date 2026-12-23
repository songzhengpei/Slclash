part of 'media_check.dart';

class _MediaEmptySignal extends StatelessWidget {
  const _MediaEmptySignal({required this.filter});

  final _MediaCheckFilter filter;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Center(
      heightFactor: 1,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: CustomPaint(
          size: const Size(146, 92),
          painter: _SignalGlobe(
            ink: surge.textPrimary,
            paper: surge.background,
            accent: filter.color(surge),
            filter: filter,
            dark: Theme.of(context).brightness == Brightness.dark,
          ),
        ),
      ),
    );
  }
}

class _SignalGlobe extends CustomPainter {
  const _SignalGlobe({
    required this.ink,
    required this.paper,
    required this.accent,
    required this.filter,
    required this.dark,
  });

  final Color ink;
  final Color paper;
  final Color accent;
  final _MediaCheckFilter filter;
  final bool dark;

  static const _earth = Rect.fromLTRB(-33, -33, 33, 33);
  static const _orbit = Rect.fromLTRB(-61, -14, 61, 14);
  static const _halfTurn = 3.141592653589793;

  Color _tone(double opacity) => ink.withValues(alpha: opacity);

  Paint _line(double width, Color color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width
    ..color = color;

  void _globe(Canvas canvas) {
    canvas.save();
    canvas.rotate(.28);
    final wash = RadialGradient(
      center: const Alignment(-.45, -.6),
      radius: .94,
      colors: [
        Colors.white.withValues(alpha: dark ? .12 : .62),
        _tone(.018),
        _tone(dark ? .045 : .085),
      ],
    );
    canvas.drawOval(_earth, Paint()..shader = wash.createShader(_earth));

    // A small downward tilt exposes the north pole. Draw only the visible
    // parallels and meridians, leaving the far hemisphere clear.
    final grid = Path()
      ..moveTo(-29, -15.7)
      ..cubicTo(-17, -9, 17, -9, 29, -15.7)
      ..moveTo(-33, 0)
      ..cubicTo(-18, 8, 18, 8, 33, 0)
      ..moveTo(-28, 17.5)
      ..cubicTo(-15, 23.5, 15, 23.5, 28, 17.5)
      ..moveTo(0, -32.5)
      ..lineTo(0, 33);
    for (final side in [-1.0, 1.0]) {
      grid
        ..moveTo(0, -32.5)
        ..cubicTo(side * 23, -28, side * 26, 18, side * 5, 32.6);
    }
    canvas.drawPath(grid, _line(.85, _tone(dark ? .23 : .21)));
    final rim = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [_tone(.52), _tone(.23), _tone(.41)],
    );
    canvas.drawOval(_earth, _line(1.1, ink)..shader = rim.createShader(_earth));
    canvas.restore();
  }

  void _beacon(Canvas canvas, Offset point) {
    final halo = Rect.fromCircle(center: point, radius: 12);
    final light = RadialGradient(
      colors: [accent.withValues(alpha: .26), accent.withValues(alpha: 0)],
    );
    canvas.drawOval(halo, Paint()..shader = light.createShader(halo));
    canvas.drawCircle(point, 6, _line(.9, accent.withValues(alpha: .42)));
    canvas.drawCircle(point, 4.2, Paint()..color = paper);
    canvas.drawCircle(point, 3, Paint()..color = accent);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    _globe(canvas);

    // Keep both halves of the route on one ellipse. The rear arc stops
    // behind the sphere, the nearer arc clears the grid as it crosses.
    final (angle, destination) = switch (filter) {
      _MediaCheckFilter.chatGPT => (-.43, .51),
      _MediaCheckFilter.youTubeCN => (-.32, .81),
      _MediaCheckFilter.green => (-.54, .68),
    };
    canvas.rotate(angle);
    final back = Path()..addArc(_orbit, _halfTurn, _halfTurn);
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(_orbit.inflate(22))
        ..addOval(_earth),
    );
    canvas.drawPath(back, _line(1, _tone(.29)));
    canvas.restore();

    Offset onOrbit(double radians) =>
        Offset.fromDirection(radians).scale(61, 14);
    final source = onOrbit(2.64);
    final target = onOrbit(destination);
    final route = LinearGradient(
      colors: [
        _tone(.28),
        _tone(.65),
        Color.lerp(ink, accent, .62)!.withValues(alpha: .82),
        accent,
        _tone(.29),
      ],
      stops: [.0, .24, .62, (target.dx + 61) / 122, 1],
    );
    final front = Path()..addArc(_orbit, 0, _halfTurn);
    canvas.save();
    canvas.clipPath(Path()..addOval(_earth.inflate(1)));
    canvas.drawPath(front, _line(4, paper.withValues(alpha: .82)));
    canvas.restore();
    canvas.drawPath(
      front,
      _line(1.55, ink)..shader = route.createShader(_orbit),
    );
    canvas.drawCircle(source, 3.6, Paint()..color = paper);
    canvas.drawCircle(source, 2.6, _line(1.4, _tone(.64)));
    canvas.drawCircle(onOrbit(-2.39), 2, Paint()..color = _tone(.55));
    _beacon(canvas, target);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignalGlobe oldDelegate) =>
      oldDelegate.filter != filter ||
      oldDelegate.ink != ink ||
      oldDelegate.paper != paper ||
      oldDelegate.accent != accent ||
      oldDelegate.dark != dark;
}
