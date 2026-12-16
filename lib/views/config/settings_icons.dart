part of 'settings_groups.dart';

enum SettingsGlyph {
  port,
  lan,
  controller,
  ipv6,
  hosts,
  dns,
  testUrl,
  delay,
  tcp,
  logs,
  ua,
  process,
  geo,
  access,
  rules,
  script,
  minimize,
  run,
  hidden,
  animate,
  close,
  usage,
  update,
}

class _SettingsIcon extends CustomPainter {
  const _SettingsIcon(this.glyph, this.color);
  final SettingsGlyph glyph;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void draw(Path path) => canvas.drawPath(path, pen);
    void line(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void circle(double x, double y, double r) =>
        canvas.drawCircle(Offset(x, y), r, pen);
    void box(double x, double y, double w, double h) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        const Radius.circular(2),
      ),
      pen,
    );
    switch (glyph) {
      case SettingsGlyph.port:
        box(2, 3, 16, 12);
        draw(
          Path()
            ..moveTo(5, 15)
            ..lineTo(5, 17)
            ..lineTo(15, 17)
            ..lineTo(15, 15),
        );
        for (final x in [5.5, 8.5, 11.5, 14.5]) {
          line(x, 6.5, x, 9);
        }
      case SettingsGlyph.lan:
        box(7, 1.5, 6, 5);
        box(1.5, 13.5, 6, 5);
        box(12.5, 13.5, 6, 5);
        draw(
          Path()
            ..moveTo(4.5, 13.5)
            ..lineTo(4.5, 10)
            ..lineTo(15.5, 10)
            ..lineTo(15.5, 13.5),
        );
        line(10, 6.5, 10, 10);
      case SettingsGlyph.controller:
        box(1.5, 3, 17, 14);
        draw(
          Path()
            ..moveTo(5, 7)
            ..lineTo(8, 10)
            ..lineTo(5, 13),
        );
        line(11, 13, 15, 13);
      case SettingsGlyph.ipv6:
        draw(
          Path()
            ..moveTo(10, 1.5)
            ..lineTo(17.5, 5.7)
            ..lineTo(17.5, 14.3)
            ..lineTo(10, 18.5)
            ..lineTo(2.5, 14.3)
            ..lineTo(2.5, 5.7)
            ..close()
            ..moveTo(11, 6)
            ..quadraticBezierTo(7.5, 8, 7.5, 11.5),
        );
        circle(10, 11.5, 2.5);
      case SettingsGlyph.hosts:
        box(3.5, 2, 13, 16);
        for (final y in [6.0, 10.0, 14.0]) {
          line(7, y, y == 14 ? 10 : 13, y);
        }
      case SettingsGlyph.dns:
        for (final y in [2.5, 11.5]) {
          box(2, y, 16, 6);
          line(5.3, y + 3, 6.1, y + 3);
          line(12, y + 3, 14.7, y + 3);
        }
      case SettingsGlyph.testUrl:
        line(7, 13, 13, 7);
        draw(
          Path()
            ..moveTo(8, 6)
            ..lineTo(11, 3)
            ..cubicTo(15, -1, 21, 5, 17, 9)
            ..lineTo(14, 12)
            ..moveTo(12, 14)
            ..lineTo(9, 17)
            ..cubicTo(5, 21, -1, 15, 3, 11)
            ..lineTo(6, 8),
        );
      case SettingsGlyph.delay:
        circle(10, 11.5, 6.7);
        line(8, 1.5, 12, 1.5);
        line(10, 1.5, 10, 4.5);
        line(10, 11.5, 13, 8.5);
        line(15, 6, 16.5, 4.5);
      case SettingsGlyph.tcp:
        for (final y in [6.0, 14.0]) {
          draw(
            Path()
              ..moveTo(2, y)
              ..lineTo(17, y)
              ..moveTo(14, y - 3)
              ..lineTo(17, y)
              ..lineTo(14, y + 3),
          );
        }
      case SettingsGlyph.logs:
        for (final y in [4.5, 10.0, 15.5]) {
          circle(3, y, .5);
          line(7, y, 17, y);
        }
      case SettingsGlyph.ua:
        box(2, 3, 16, 11);
        line(10, 14, 10, 17);
        line(6, 17, 14, 17);
      case SettingsGlyph.process:
        circle(8.5, 8.5, 6.5);
        line(13, 13, 18, 18);
        draw(
          Path()
            ..moveTo(4.5, 9)
            ..lineTo(6.5, 9)
            ..lineTo(8, 6.5)
            ..lineTo(10, 11)
            ..lineTo(11, 9)
            ..lineTo(12.5, 9),
        );
      case SettingsGlyph.geo:
        circle(10, 10, 8);
        line(2, 10, 18, 10);
        canvas.drawOval(const Rect.fromLTWH(6.4, 2, 7.2, 16), pen);
      case SettingsGlyph.access:
        for (final x in [2.5, 11.5]) {
          for (final y in [2.5, 11.5]) {
            box(x, y, 6, 6);
          }
        }
      case SettingsGlyph.rules:
        circle(4, 4, 2.2);
        circle(4, 16, 2.2);
        circle(16, 4, 2.2);
        line(4, 6.2, 4, 13.8);
        draw(
          Path()
            ..moveTo(4, 13.8)
            ..cubicTo(4, 8, 16, 12, 16, 6.2),
        );
      case SettingsGlyph.script:
        draw(
          Path()
            ..moveTo(5.5, 6)
            ..lineTo(2, 10)
            ..lineTo(5.5, 14)
            ..moveTo(14.5, 6)
            ..lineTo(18, 10)
            ..lineTo(14.5, 14),
        );
        line(12, 3, 8, 17);
      case SettingsGlyph.minimize:
        box(2, 3, 16, 14);
        draw(
          Path()
            ..moveTo(6, 8)
            ..lineTo(10, 12)
            ..lineTo(14, 8),
        );
      case SettingsGlyph.run:
        circle(10, 10, 8);
        draw(
          Path()
            ..moveTo(8, 6.5)
            ..lineTo(13, 10)
            ..lineTo(8, 13.5)
            ..close(),
        );
      case SettingsGlyph.hidden:
        draw(
          Path()
            ..moveTo(2, 10)
            ..quadraticBezierTo(8, -1, 18, 10)
            ..quadraticBezierTo(10, 21, 2, 10),
        );
        circle(10, 10, 2.5);
        line(2.5, 2.5, 17.5, 17.5);
      case SettingsGlyph.animate:
        box(2, 4, 10, 12);
        line(15, 5, 15, 15);
        line(18, 7, 18, 13);
      case SettingsGlyph.close:
        draw(
          Path()
            ..moveTo(8, 6)
            ..lineTo(11, 3)
            ..cubicTo(15, -1, 21, 5, 17, 9)
            ..lineTo(14, 12)
            ..moveTo(12, 14)
            ..lineTo(9, 17)
            ..cubicTo(5, 21, -1, 15, 3, 11)
            ..lineTo(6, 8),
        );
        line(3, 3, 17, 17);
      case SettingsGlyph.usage:
        line(2, 17, 18, 17);
        line(5, 13.5, 5, 9);
        line(10, 13.5, 10, 3);
        line(15, 13.5, 15, 6);
      case SettingsGlyph.update:
        canvas.drawArc(
          const Rect.fromLTWH(2, 2, 16, 16),
          -.58,
          5.06,
          false,
          pen,
        );
        draw(
          Path()
            ..moveTo(13, 2)
            ..lineTo(17, 5.5)
            ..lineTo(17, 1.5)
            ..moveTo(6.5, 10.5)
            ..lineTo(9, 13)
            ..lineTo(13, 8),
        );
    }
  }

  @override
  bool shouldRepaint(_SettingsIcon oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
