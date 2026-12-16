part of 'sl_icon.dart';

// All detail glyphs share a 24-unit grid and round, open strokes.
bool _paintDetail(
  Canvas canvas,
  IconData icon,
  Color ink,
  Color? accent,
  Brightness brightness,
) {
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final dark = brightness == Brightness.dark;
  Color tint(int light, int night) => accent == null
      ? ink
      : Color(dark ? night : light).withValues(alpha: accent.a);
  final teal = accent ?? ink;
  final blue = tint(0xff387ed2, 0xff7cbaff);
  final purple = tint(0xff8660ce, 0xffb59afa);
  final amber = tint(0xffbd7414, 0xffffc36a);
  void path(Path p, [Color? c]) => canvas.drawPath(p, pen..color = c ?? ink);
  void line(List<double> points, [Color? c]) {
    final p = Path()..moveTo(points[0], points[1]);
    for (int i = 2; i < points.length; i += 2) {
      p.lineTo(points[i], points[i + 1]);
    }
    path(p, c);
  }

  void circle(double x, double y, double r, [Color? c]) =>
      canvas.drawCircle(Offset(x, y), r, pen..color = c ?? ink);
  void dot(double x, double y, [Color? c, double r = 1.25]) =>
      canvas.drawCircle(Offset(x, y), r, Paint()..color = c ?? ink);
  void box(
    double l,
    double t,
    double r,
    double b, [
    double radius = 2.5,
    Color? c,
  ]) => canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTRB(l, t, r, b), Radius.circular(radius)),
    pen..color = c ?? ink,
  );
  void arc(
    double x,
    double y,
    double radius,
    double start,
    double sweep, [
    Color? c,
  ]) => canvas.drawArc(
    Rect.fromCircle(center: Offset(x, y), radius: radius),
    start,
    sweep,
    false,
    pen..color = c ?? ink,
  );
  void slash() => line([3, 3, 21, 21]);
  void globe(double x, double y, double radius) {
    circle(x, y, radius);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x, y),
        width: radius * .85,
        height: 2 * radius,
      ),
      pen,
    );
    line([x - radius, y, x + radius, y]);
  }

  void star(double x, double y, double radius, Color c) {
    final p = Path();
    for (int i = 0; i < 10; i++) {
      final a = math.pi * (i / 5 - .5);
      final r = i.isEven ? radius : radius * .5;
      final dx = x + math.cos(a) * r;
      final dy = y + math.sin(a) * r;
      if (i == 0) {
        p.moveTo(dx, dy);
      } else {
        p.lineTo(dx, dy);
      }
    }
    path(p..close(), c);
  }

  void pulse(Color c) => line([2, 12, 7, 12, 10, 6, 14, 18, 17, 12, 22, 12], c);
  switch (icon) {
    case SurgeIcons.account:
    case SurgeIcons.accountBox:
      if (icon == SurgeIcons.account) {
        circle(12, 12, 9.5);
      } else {
        box(2.75, 2.75, 21.25, 21.25, 4);
      }
      circle(12, 9, 3);
      path(
        Path()
          ..moveTo(6.5, 17.5)
          ..cubicTo(8, 13, 16, 13, 17.5, 17.5),
        teal,
      );
    case SurgeIcons.api:
      line([8, 3, 4, 3, 4, 21, 8, 21]);
      line([16, 3, 20, 3, 20, 21, 16, 21]);
      line([8, 12, 16, 12], blue);
      line([12, 8, 12, 16], blue);
    case SurgeIcons.appearance:
      path(
        Path()
          ..moveTo(13, 21.5)
          ..cubicTo(1, 22, -1, 7, 8, 3.5)
          ..cubicTo(16, 0, 23, 6, 21, 12)
          ..cubicTo(19, 17, 12, 12, 14, 17)
          ..quadraticBezierTo(16, 21, 13, 21.5)
          ..close(),
      );
      dot(7, 12);
      dot(10, 7.5, teal);
      dot(15.5, 8, purple);
    case SurgeIcons.colorize:
      line([14, 6, 17.5, 2.5, 21.5, 6.5, 18, 10]);
      line([12, 5, 19, 12]);
      line([13, 7, 4, 16, 3, 21, 8, 20, 17, 11]);
    case SurgeIcons.contrast:
      circle(12, 12, 9.5);
      canvas.drawArc(
        const Rect.fromLTWH(5, 5, 14, 14),
        -math.pi / 2,
        math.pi,
        true,
        Paint()..color = ink,
      );
    case SurgeIcons.blur:
      for (var x = 0; x < 5; x++) {
        for (var y = 0; y < 5; y++) {
          final d = (x - 2).abs() + (y - 2).abs();
          if (d <= 3) {
            dot(4 + 4.0 * x, 4 + 4.0 * y, d == 0 ? purple : ink, 1.7 - .29 * d);
          }
        }
      }
    case SurgeIcons.themeLight:
      circle(12, 12, 4.7, amber);
      for (int i = 0; i < 8; i++) {
        final x = math.cos(i * math.pi / 4), y = math.sin(i * math.pi / 4);
        line([12 + 8 * x, 12 + 8 * y, 12 + 10 * x, 12 + 10 * y]);
      }
    case SurgeIcons.themeDark:
      path(
        Path()
          ..moveTo(10, 2.8)
          ..cubicTo(-1, 5, 1, 22, 13, 21)
          ..quadraticBezierTo(19, 20.5, 21, 14)
          ..cubicTo(14, 17, 7, 10, 10, 2.8)
          ..close(),
      );
      line([17, 3, 17, 8], purple);
      line([14.5, 5.5, 19.5, 5.5], purple);
    case SurgeIcons.language:
      globe(12, 12, 9.5);
    case SurgeIcons.keyboard:
      box(1.8, 5, 22.2, 19, 3);
      for (final y in [9.0, 12.5]) {
        for (double x = 6; x <= 18; x += 4) {
          dot(x, y, ink, .95);
        }
      }
      line([9, 16, 15, 16], teal);
    case SurgeIcons.computer:
      box(3, 4, 21, 17, 2.5);
      line([2, 20.5, 22, 20.5]);
      line([9.5, 13.5, 14.5, 13.5], blue);
    case SurgeIcons.memory:
    case SurgeIcons.developer:
      box(4.5, 4.5, 19.5, 19.5, 3);
      for (final n in [9.0, 15.0]) {
        line([n, 2, n, 4.5]);
        line([n, 19.5, n, 22]);
        line([2, n, 4.5, n]);
        line([19.5, n, 22, n]);
      }
      if (icon == SurgeIcons.memory) {
        box(9, 9, 15, 15, 1, teal);
      } else {
        line([8, 10, 10, 12, 8, 14]);
        line([12, 14, 15.5, 14], teal);
      }
    case SurgeIcons.storage:
      for (final y in [3.5, 13.5]) {
        box(2.5, y, 21.5, y + 7);
        dot(6.5, y + 3.5, purple);
        line([14, y + 3.5, 17.5, y + 3.5]);
      }
    case SurgeIcons.library:
      box(7, 2.5, 20.5, 17.5, 2);
      line([11, 7, 16.5, 7], blue);
      line([11, 11, 15, 11]);
      path(
        Path()
          ..moveTo(3, 7)
          ..lineTo(3, 19)
          ..quadraticBezierTo(3, 21.5, 5.5, 21.5)
          ..lineTo(16, 21.5),
      );
    case SurgeIcons.list:
      for (final y in [5.5, 12.0, 18.5]) {
        dot(4, y);
        line([9, y, 21, y]);
      }
    case SurgeIcons.twoColumns:
    case SurgeIcons.dashboardCustomize:
      box(3, 3, 10, 10, 1.8);
      box(14, 3, 21, 10, 1.8);
      box(3, 14, 10, 21, 1.8);
      if (icon == SurgeIcons.twoColumns) {
        box(14, 14, 21, 21, 1.8);
      } else {
        line([17.5, 14, 17.5, 21], teal);
        line([14, 17.5, 21, 17.5], teal);
      }
    case SurgeIcons.timeline:
      line([3, 17, 9, 10, 14, 14, 21, 6]);
      dot(3, 17, ink, 1.9);
      dot(9, 10, ink, 1.9);
      dot(14, 14, ink, 1.9);
      dot(21, 6, blue, 2.1);
    case SurgeIcons.schedule:
      circle(12, 12, 9.5);
      line([12, 6.5, 12, 12, 16, 14.5], teal);
    case SurgeIcons.timer:
      circle(12, 13.5, 8);
      line([9, 2, 15, 2]);
      line([18, 7.5, 20, 5.5]);
      line([12, 13.5, 15.5, 10], amber);
    case SurgeIcons.settings:
      for (final y in [5.0, 12.0, 19.0]) {
        final x = y == 12 ? 16.0 : 8.0;
        line([3, y, 21, y]);
        dot(x, y, ink, 2.5);
      }
    case SurgeIcons.build:
      path(
        Path()
          ..moveTo(13, 11)
          ..cubicTo(11, 6, 15, 1.5, 20, 3)
          ..lineTo(16, 7)
          ..lineTo(17, 9)
          ..lineTo(21.5, 5.5)
          ..cubicTo(23, 11, 18, 14, 14, 13)
          ..lineTo(6.5, 20.5)
          ..cubicTo(3.5, 23, 1, 19, 3.5, 17)
          ..close(),
      );
    case SurgeIcons.code:
    case SurgeIcons.codeOff:
      line([7, 7, 2.5, 12, 7, 17]);
      line([17, 7, 21.5, 12, 17, 17]);
      if (icon == SurgeIcons.code) {
        line([14, 4, 10, 20], teal);
      } else {
        slash();
      }
    case SurgeIcons.compress:
      line([4, 10, 20, 10]);
      line([4, 14, 20, 14]);
      line([9, 4, 12, 7, 15, 4]);
      line([9, 20, 12, 17, 15, 20]);
    case SurgeIcons.polymer:
      line([
        2,
        12,
        7,
        4,
        11,
        4,
        5,
        14,
        8,
        19,
        16,
        5,
        21,
        12,
        16,
        20,
        12.5,
        20,
        18,
        11,
      ]);
    case SurgeIcons.doubleArrow:
      line([5, 5, 12, 12, 5, 19]);
      line([12, 5, 19, 12, 12, 19]);
    case SurgeIcons.water:
      path(
        Path()
          ..moveTo(12, 2.5)
          ..cubicTo(9, 6, 4.5, 11, 4.5, 14.5)
          ..cubicTo(4.5, 24, 19.5, 24, 19.5, 14.5)
          ..cubicTo(19.5, 11, 15, 6, 12, 2.5)
          ..close(),
      );
      path(
        Path()
          ..moveTo(8, 14)
          ..quadraticBezierTo(8, 17, 11, 17.5),
        blue,
      );
    case SurgeIcons.map:
      line([
        2.5,
        6,
        9,
        3,
        15,
        6,
        21.5,
        3,
        21.5,
        18,
        15,
        21,
        9,
        18,
        2.5,
        21,
        2.5,
        6,
      ]);
      line([9, 3, 9, 18]);
      line([15, 6, 15, 21], blue);
    case SurgeIcons.explore:
      circle(12, 12, 9.5);
      line([7, 17, 10, 10, 17, 7, 14, 14, 7, 17], blue);
    case SurgeIcons.update:
      arc(12, 12, 9, -2.5, 5.45);
      line([4.8, 2, 4.8, 7, 9.8, 7]);
      line([12, 8, 12, 12, 16, 14]);
    case SurgeIcons.systemUpdate:
      box(2, 4, 22, 17, 2.5);
      line([8, 21, 16, 21]);
      line([12, 7, 12, 14, 9, 11], teal);
      line([12, 14, 15, 11], teal);
    case SurgeIcons.password:
      for (final x in [5.0, 12.0, 19.0]) {
        line([x - 2, 8, x + 2, 12]);
        line([x + 2, 8, x - 2, 12]);
      }
      line([3, 17, 21, 17]);
    case SurgeIcons.lock:
      box(4, 10, 20, 21, 3);
      path(
        Path()
          ..moveTo(7, 10)
          ..lineTo(7, 7.5)
          ..cubicTo(7, 1, 17, 1, 17, 7.5)
          ..lineTo(17, 10),
      );
      line([12, 14, 12, 17]);
    case SurgeIcons.apps:
      for (double x = 5; x <= 19; x += 7) {
        for (double y = 5; y <= 19; y += 7) {
          box(
            x - 1.9,
            y - 1.9,
            x + 1.9,
            y + 1.9,
            1.25,
            x == 19 && y == 5 ? teal : ink,
          );
        }
      }
    case SurgeIcons.agenda:
      box(3, 3, 21, 10);
      box(3, 14, 21, 21);
    case SurgeIcons.alignLeft:
      for (final y in [4.5, 9.5, 14.5, 19.5]) {
        line([3, y, y == 9.5 || y == 19.5 ? 14 : 21, y]);
      }
    case SurgeIcons.stars:
      star(12, 12.5, 10, ink);
    case SurgeIcons.rocket:
      path(
        Path()
          ..moveTo(6.5, 12.5)
          ..quadraticBezierTo(11, 3, 21, 3)
          ..quadraticBezierTo(21, 13, 11.5, 17.5)
          ..close(),
      );
      line([8, 10, 5, 10, 2, 14, 7, 14]);
      line([10, 17, 10, 22, 14, 19, 14, 16]);
      circle(15, 9, 1.8);
      line([6.5, 17.5, 3.5, 20.5], amber);
    case SurgeIcons.autoAwesome:
      path(
        Path()
          ..moveTo(9.5, 4)
          ..quadraticBezierTo(10, 12, 17, 13)
          ..quadraticBezierTo(10, 14, 9.5, 22)
          ..quadraticBezierTo(9, 14, 2, 13)
          ..quadraticBezierTo(9, 12, 9.5, 4)
          ..close(),
      );
      line([18, 2, 18, 8], purple);
      line([15, 5, 21, 5], purple);
    case SurgeIcons.style:
      box(3, 3, 10, 21, 2);
      dot(6.5, 17);
      line([10, 10, 15, 4, 20, 9, 10, 19]);
      line([14, 16, 21, 16, 21, 21, 8, 21]);
    case SurgeIcons.swap:
      line([3, 8, 21, 8, 17, 4]);
      line([21, 16, 3, 16, 7, 20]);
    case SurgeIcons.emergency:
      for (var i = 0; i < 3; i++) {
        final dx = 9 * math.sin(i * math.pi / 3),
            dy = 9 * math.cos(i * math.pi / 3);
        line([12 - dx, 12 - dy, 12 + dx, 12 + dy]);
      }
    case SurgeIcons.verticalAlignTop:
      line([3, 4, 21, 4]);
      line([12, 21, 12, 8, 6.5, 13.5]);
      line([12, 8, 17.5, 13.5]);
    case SurgeIcons.camera:
      path(
        Path()
          ..moveTo(5, 6.5)
          ..lineTo(8, 6.5)
          ..lineTo(10, 3.5)
          ..lineTo(14, 3.5)
          ..lineTo(16, 6.5)
          ..lineTo(19, 6.5)
          ..quadraticBezierTo(22, 6.5, 22, 9.5)
          ..lineTo(22, 17)
          ..quadraticBezierTo(22, 20, 19, 20)
          ..lineTo(5, 20)
          ..quadraticBezierTo(2, 20, 2, 17)
          ..lineTo(2, 9.5)
          ..quadraticBezierTo(2, 6.5, 5, 6.5)
          ..close(),
      );
      circle(12, 13, 4, teal);
    case SurgeIcons.flashOff:
      line([9, 6, 11, 3, 16, 3, 13, 9, 19, 9, 16, 13]);
      line([7, 10, 5, 14, 11, 14, 9, 21, 13, 16]);
      slash();
    case SurgeIcons.flashOn:
      line([11, 3, 16, 3, 13, 10, 20, 10, 9, 22, 11, 14, 4, 14, 11, 3]);
    case SurgeIcons.flashAuto:
      line([7, 3, 11, 3, 8, 10, 13, 10, 5, 21, 6, 14, 2, 14, 7, 3]);
      line([14, 16, 18, 5, 22, 16]);
      line([15.5, 13, 20.5, 13]);
    case SurgeIcons.monitorHealth:
      box(2.5, 4, 21.5, 20, 3.5);
      line([5, 12, 8, 12, 10, 8, 14, 16, 16, 12, 19, 12], teal);
    case SurgeIcons.mediaCheck:
      box(3, 2.5, 21, 21.5, 4);
      line([7, 8, 9, 10, 12, 6.5], teal);
      line([15, 8.5, 17.5, 8.5]);
      line([7, 14, 9, 16, 12, 12.5]);
      line([15, 14.5, 17.5, 14.5]);
    case SurgeIcons.gpt:
      path(
        Path()
          ..moveTo(7, 3.5)
          ..lineTo(17, 3.5)
          ..quadraticBezierTo(21.5, 3.5, 21.5, 8)
          ..lineTo(21.5, 13)
          ..quadraticBezierTo(21.5, 17.5, 17, 17.5)
          ..lineTo(12, 17.5)
          ..lineTo(6, 21)
          ..lineTo(6, 17.5)
          ..quadraticBezierTo(2.5, 17, 2.5, 13)
          ..lineTo(2.5, 8)
          ..quadraticBezierTo(2.5, 3.5, 7, 3.5)
          ..close(),
      );
      for (final x in [7.5, 12.0, 16.5]) {
        dot(x, 10.5, purple);
      }
    case SurgeIcons.youtube:
      box(2, 5, 22, 19, 4.5);
      canvas.drawPath(
        Path()
          ..moveTo(10, 8.5)
          ..lineTo(16, 12)
          ..lineTo(10, 15.5)
          ..close(),
        Paint()..color = amber,
      );
    case SurgeIcons.health:
      pulse(teal);
    case SurgeIcons.wifiDisabled:
      arc(12, 17, 14, -1.8, 1.05);
      arc(12, 17, 9, -1.38, .65);
      arc(12, 17, 14, -2.38, .21);
      arc(12, 17, 9, -2.38, .6);
      dot(12, 17.5, ink, 1.7);
      slash();
    default:
      return false;
  }
  return true;
}
