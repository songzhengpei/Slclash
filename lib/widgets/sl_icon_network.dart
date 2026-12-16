part of 'sl_icon.dart';

@visibleForTesting
bool? debugNetworkDetectionRenewal;

bool get networkDetectionRenewal {
  var enabled = useR53;
  assert(() {
    enabled = debugNetworkDetectionRenewal ?? enabled;
    return true;
  }());
  return enabled;
}

bool _paintNetwork(
  Canvas canvas,
  IconData icon,
  Color ink,
  Color? accent,
  Brightness brightness,
) {
  final dark = brightness == Brightness.dark;
  Color tint(int light, int night) => accent == null
      ? ink
      : Color(dark ? night : light).withValues(alpha: accent.a);
  final teal = tint(0xff198d79, 0xff5ed9bd);
  final blue = tint(0xff387ed2, 0xff7cbaff);
  final violet = tint(0xff8660ce, 0xffb59afa);
  final amber = tint(0xffc57b16, 0xffffc36a);
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = ink;
  Paint paint(Color? color, bool fill) => pen
    ..color = color ?? ink
    ..style = fill ? PaintingStyle.fill : PaintingStyle.stroke;
  // Filled nav shapes keep the same outer bounds as their stroked twins.
  final edge = switch (icon) {
    SurgeIcons.dashboardFilled ||
    SurgeIcons.proxiesFilled ||
    SurgeIcons.profilesFilled ||
    SurgeIcons.toolsFilled => pen.strokeWidth / 2,
    _ => 0.0,
  };
  void circle(
    double x,
    double y,
    double r, {
    Color? color,
    bool fill = false,
  }) => canvas.drawCircle(Offset(x, y), r + edge, paint(color, fill));
  void line(double x, double y, double x2, double y2, [Color? color]) =>
      canvas.drawLine(Offset(x, y), Offset(x2, y2), paint(color, false));
  void box(
    double x,
    double y,
    double x2,
    double y2,
    double r, {
    Color? color,
    bool fill = false,
  }) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTRB(x, y, x2, y2),
      Radius.circular(r),
    ).inflate(fill ? edge : 0),
    paint(color, fill),
  );
  void path(Path path, [Color? color]) =>
      canvas.drawPath(path, paint(color, false));

  switch (icon) {
    case SurgeIcons.dashboard:
    case SurgeIcons.dashboardFilled:
    case SurgeIcons.dashboardOutlined:
      final active = icon == SurgeIcons.dashboardFilled;
      box(3, 3, 10, 13, 2, fill: active);
      box(3, 17, 10, 21, 1.8);
      box(14, 3, 21, 7, 1.8);
      box(14, 11, 21, 21, 2, fill: active, color: teal);
    case SurgeIcons.proxiesFilled:
    case SurgeIcons.proxiesOutlined:
    case SurgeIcons.proxyGroup:
      final active = icon == SurgeIcons.proxiesFilled;
      line(8.5, 10.5, 15.5, 6.5);
      line(8.5, 13.5, 15.5, 17.5);
      circle(6, 12, 3, fill: active, color: blue);
      circle(18, 5, 2.8, fill: active);
      circle(18, 19, 2.8, fill: active);
    case SurgeIcons.profiles:
    case SurgeIcons.profilesFilled:
    case SurgeIcons.profilesOutlined:
      path(
        Path()
          ..moveTo(2.75, 11)
          ..lineTo(2.75, 6.5)
          ..quadraticBezierTo(2.75, 4, 5.25, 4)
          ..lineTo(9, 4)
          ..lineTo(11.5, 6.5)
          ..lineTo(18.5, 6.5)
          ..quadraticBezierTo(21.25, 6.5, 21.25, 9.25)
          ..lineTo(21.25, 11),
      );
      box(
        2.75,
        10,
        21.25,
        20.5,
        2.6,
        fill: icon == SurgeIcons.profilesFilled,
        color: violet,
      );
    case SurgeIcons.tools:
    case SurgeIcons.toolsFilled:
    case SurgeIcons.toolsOutlined:
      for (final (x, y) in const [(4.75, 8.5), (12.0, 15.5), (19.25, 8.5)]) {
        line(x, 3, x, y - 2.4);
        line(x, y + 2.4, x, 21);
        circle(
          x,
          y,
          2.4,
          color: x == 12 ? amber : ink,
          fill: icon == SurgeIcons.toolsFilled,
        );
      }
    case SurgeIcons.fallback:
      circle(12, 12, 3, fill: true);
    case SurgeIcons.requests:
      path(
        Path()
          ..moveTo(7.5, 19)
          ..lineTo(7.5, 3.75)
          ..moveTo(3.5, 7.75)
          ..lineTo(7.5, 3.75)
          ..lineTo(11.5, 7.75),
      );
      path(
        Path()
          ..moveTo(16.5, 5)
          ..lineTo(16.5, 20.25)
          ..moveTo(12.5, 16.25)
          ..lineTo(16.5, 20.25)
          ..lineTo(20.5, 16.25),
        teal,
      );
    case SurgeIcons.connections:
    case SurgeIcons.localNetwork:
      path(
        Path()
          ..moveTo(12, 8)
          ..lineTo(12, 11.5)
          ..moveTo(5.5, 15.5)
          ..lineTo(5.5, 14)
          ..quadraticBezierTo(5.5, 11.5, 8, 11.5)
          ..lineTo(16, 11.5)
          ..quadraticBezierTo(18.5, 11.5, 18.5, 14)
          ..lineTo(18.5, 15.5),
      );
      circle(5.5, 18, 2.55);
      circle(18.5, 18, 2.55);
      circle(12, 5.5, 2.6, color: blue);
    case SurgeIcons.resources:
      for (final y in [12.25, 16.5]) {
        path(
          Path()
            ..moveTo(3, y)
            ..lineTo(12, y + 4.5)
            ..lineTo(21, y),
        );
      }
      path(
        Path()
          ..moveTo(3, 8)
          ..lineTo(12, 3.5)
          ..lineTo(21, 8)
          ..lineTo(12, 12.5)
          ..close(),
        violet,
      );
    // SurgeIcons.proxies and SurgeIcons.logs share the same Material codepoint.
    case SurgeIcons.logs:
      box(2.5, 4, 21.5, 20, 4);
      path(
        Path()
          ..moveTo(7, 9)
          ..lineTo(10.25, 12)
          ..lineTo(7, 15),
      );
      line(13, 15, 17, 15, amber);
    case SurgeIcons.selector:
    case SurgeIcons.target:
      circle(12, 12, icon == SurgeIcons.selector ? 9 : 7.3);
      circle(12, 12, 2.7, fill: true, color: blue);
      if (icon == SurgeIcons.target) {
        line(12, 2, 12, 4.5);
        line(12, 19.5, 12, 22);
        line(2, 12, 4.5, 12);
        line(19.5, 12, 22, 12);
      }
    case SurgeIcons.route:
      circle(5, 18, 2.5);
      circle(19, 6, 2.5, color: teal);
      path(
        Path()
          ..moveTo(7.5, 18)
          ..lineTo(17, 18)
          ..cubicTo(21, 18, 21, 12, 17, 12)
          ..lineTo(7, 12)
          ..cubicTo(3, 12, 3, 6, 7, 6)
          ..lineTo(16.5, 6),
      );
    case SurgeIcons.rule:
      for (final y in [6.5, 12.0, 17.5]) {
        line(3, y, 10, y);
      }
      path(
        Path()
          ..moveTo(14, 7)
          ..lineTo(16.5, 9.5)
          ..lineTo(21, 4.5),
        teal,
      );
      line(15, 15, 20, 20);
      line(20, 15, 15, 20);
    case SurgeIcons.network:
      circle(12, 12, 9.25);
      canvas.drawOval(const Rect.fromLTRB(8, 2.75, 16, 21.25), pen);
      line(3, 12, 21, 12, blue);
    case SurgeIcons.networkCheck:
      if (networkDetectionRenewal) {
        circle(12, 12, 9.25);
        pen.strokeWidth = 1.55;
        canvas.drawOval(const Rect.fromLTRB(8, 2.75, 16, 21.25), pen);
        pen.strokeWidth = 2;
        path(
          Path()
            ..moveTo(3, 12)
            ..lineTo(9.25, 12)
            ..lineTo(11.25, 9.75)
            ..lineTo(13, 14.25)
            ..lineTo(14.75, 12)
            ..lineTo(21, 12),
          teal,
        );
        return true;
      }
      path(
        Path()
          ..moveTo(2, 7.75)
          ..quadraticBezierTo(12, -.5, 22, 7.75)
          ..moveTo(5, 11.5)
          ..quadraticBezierTo(12, 5.5, 19, 11.5),
      );
      path(
        Path()
          ..moveTo(8.5, 17)
          ..lineTo(11, 19.5)
          ..lineTo(16, 14),
        teal,
      );
    case SurgeIcons.networkPing:
      path(
        Path()
          ..moveTo(2, 12)
          ..lineTo(6.5, 12)
          ..lineTo(10, 4)
          ..lineTo(14, 20)
          ..lineTo(17.5, 12)
          ..lineTo(22, 12),
      );
    case SurgeIcons.speed:
      path(
        Path()
          ..moveTo(4, 18.5)
          ..cubicTo(-.5, 11, 5, 4.5, 12, 4.5)
          ..cubicTo(19, 4.5, 24.5, 11, 20, 18.5)
          ..close(),
      );
      line(12, 14, 16.25, 9.5, amber);
      circle(12, 14, 1.65, color: amber, fill: true);
    case SurgeIcons.traffic:
      line(3, 20.5, 21, 20.5);
      pen.strokeWidth = 2.6;
      line(5, 16, 5, 11);
      line(12, 16, 12, 4, violet);
      line(19, 16, 19, 8);
    case SurgeIcons.outboundMode:
      path(
        Path()
          ..moveTo(12, 21)
          ..lineTo(12, 13)
          ..lineTo(4, 5)
          ..moveTo(4, 10.5)
          ..lineTo(4, 5)
          ..lineTo(9.5, 5),
      );
      path(
        Path()
          ..moveTo(12, 13)
          ..lineTo(20, 5)
          ..moveTo(14.5, 5)
          ..lineTo(20, 5)
          ..lineTo(20, 10.5),
        teal,
      );
    case SurgeIcons.dns:
      for (final y in [3.5, 13.5]) {
        box(3, y, 21, y + 7, 2.3);
        circle(7, y + 3.5, 1.2, fill: true, color: blue);
      }
    case SurgeIcons.vpn:
      path(
        Path()
          ..moveTo(12, 2.5)
          ..lineTo(20, 5.75)
          ..lineTo(20, 11)
          ..quadraticBezierTo(20, 18, 12, 21.5)
          ..quadraticBezierTo(4, 18, 4, 11)
          ..lineTo(4, 5.75)
          ..close(),
      );
      path(
        Path()
          ..moveTo(8.5, 11.5)
          ..lineTo(11, 14)
          ..lineTo(15.75, 9),
        teal,
      );
    case SurgeIcons.vpnKey:
      circle(7.5, 12, 5);
      line(12.5, 12, 21.5, 12);
      line(20.5, 12, 20.5, 16);
      line(16.5, 12, 16.5, 14.5);
    case SurgeIcons.connection:
      path(
        Path()
          ..moveTo(10, 16)
          ..lineTo(5, 16)
          ..quadraticBezierTo(3, 16, 3, 14)
          ..lineTo(3, 6)
          ..quadraticBezierTo(3, 4, 5, 4)
          ..lineTo(17, 4)
          ..quadraticBezierTo(19, 4, 19, 6)
          ..lineTo(19, 7),
      );
      line(8, 16, 8, 20);
      line(5, 20, 11, 20);
      box(14, 10, 21, 20, 1.7, color: blue);
    case SurgeIcons.hub:
      circle(12, 12, 3, color: violet);
      for (final (x, y) in const [
        (5.0, 5.0),
        (19.0, 5.0),
        (5.0, 19.0),
        (19.0, 19.0),
      ]) {
        circle(x, y, 2.25);
        canvas.drawLine(
          Offset.lerp(const Offset(12, 12), Offset(x, y), .31)!,
          Offset.lerp(const Offset(12, 12), Offset(x, y), .77)!,
          pen,
        );
      }
    case SurgeIcons.block:
      circle(12, 12, 9);
      line(6, 6, 18, 18);
    default:
      return false;
  }
  return true;
}
