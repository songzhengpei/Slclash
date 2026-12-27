part of 'settings_groups.dart';

enum SettingsGlyph { minimize, run, hidden, keepVpn, animate, close, usage, update }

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
      case SettingsGlyph.keepVpn:
        draw(
          Path()
            ..moveTo(10, 2.5)
            ..lineTo(16.5, 5)
            ..lineTo(16.5, 10)
            ..cubicTo(16.5, 14, 13.5, 16.5, 10, 17.8)
            ..cubicTo(6.5, 16.5, 3.5, 14, 3.5, 10)
            ..lineTo(3.5, 5)
            ..close(),
        );
        draw(
          Path()
            ..moveTo(7.2, 10.2)
            ..lineTo(9.2, 12.2)
            ..lineTo(13, 8.2),
        );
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
