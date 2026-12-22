import 'package:flutter/material.dart';

enum ToolGlyph {
  network,
  dns,
  config,
  access,
  traffic,
  overwrite,
  addedRules,
  scripts,
  advancedSettings,
  app,
  mcp,
  theme,
  language,
  backup,
  keyboard,
  developer,
  about,
}

class ToolIconPainter extends CustomPainter {
  const ToolIconPainter(this.glyph, this.color);
  final ToolGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    void line(double x, double y, double u, double v) => canvas.drawLine(Offset(x, y), Offset(u, v), pen);
    void circle(double x, double y, double r) => canvas.drawCircle(Offset(x, y), r, pen);
    void box(double x, double y, double w, double h, double r) =>
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)), pen);
    switch (glyph) {
      case ToolGlyph.network:
        circle(10, 10, 8);
        canvas.drawOval(const Rect.fromLTWH(6.4, 2, 7.2, 16), pen);
        line(2, 10, 18, 10);
      case ToolGlyph.dns:
        for (final y in [2.5, 11.5]) {
          box(2, y, 16, 6, 2);
          line(5.3, y + 3, 6.1, y + 3);
          line(12, y + 3, 14.7, y + 3);
        }
      case ToolGlyph.config:
        for (final (x, y) in [(7.0, 4.0), (13.0, 10.0), (8.0, 16.0)]) {
          line(2, y, x - 2, y);
          circle(x, y, 2);
          line(x + 2, y, 18, y);
        }
      case ToolGlyph.access:
        box(2, 2, 6, 6, 1.5);
        box(12, 2, 6, 6, 1.5);
        box(2, 12, 6, 6, 1.5);
        line(11.5, 15, 14, 17.5);
        line(14, 17.5, 18.5, 12);
      case ToolGlyph.traffic:
        circle(4, 10, 2);
        circle(16, 4, 2);
        circle(16, 16, 2);
        for (final y in [4.0, 16.0]) {
          canvas.drawPath(
            Path()..moveTo(6, 10)..cubicTo(11, 10, 9, y, 14, y),
            pen,
          );
        }
      case ToolGlyph.addedRules:
        for (final y in [4.0, 10.0, 16.0]) {
          line(2, y, 3, y);
          line(6, y, y == 4 ? 17 : 9, y);
        }
        line(12, 13, 18, 13);
        line(15, 10, 15, 16);
      case ToolGlyph.scripts:
        line(6, 6, 2, 10);
        line(2, 10, 6, 14);
        line(14, 6, 18, 10);
        line(18, 10, 14, 14);
        line(12, 3, 8, 17);
      case ToolGlyph.overwrite:
        box(2, 2, 6, 6, 1.5);
        box(12, 12, 6, 6, 1.5);
        canvas.drawPath(
          Path()
            ..moveTo(8, 5)
            ..lineTo(15, 5)
            ..lineTo(15, 12),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(5, 8)
            ..lineTo(5, 15)
            ..lineTo(12, 15),
          pen,
        );
      case ToolGlyph.advancedSettings:
        box(4, 4, 12, 12, 2);
        box(8, 8, 4, 4, 1);
        for (final n in [7.0, 13.0]) {
          line(n, 2, n, 4);
          line(n, 16, n, 18);
          line(2, n, 4, n);
          line(16, n, 18, n);
        }
      case ToolGlyph.app:
        for (final x in [2.5, 11.5]) {
          for (final y in [2.5, 11.5]) {
            box(x, y, 6, 6, 1.5);
          }
        }
      case ToolGlyph.mcp:
        box(2, 5, 16, 12, 4);
        line(10, 2, 10, 5);
        for (final x in [6.8, 13.2]) {
          line(x, 10, x, 12);
        }
      case ToolGlyph.theme:
        circle(10, 10, 8);
        canvas.drawArc(const Rect.fromLTWH(4.5, 4.5, 11, 11), -1.5708, 3.1416, true, Paint()..color = color);
      case ToolGlyph.language:
        line(2, 5, 12, 5);
        line(7, 2, 7, 5);
        canvas.drawPath(
          Path()
            ..moveTo(10, 5)
            ..quadraticBezierTo(9, 11, 2, 15)
            ..moveTo(4, 8)
            ..quadraticBezierTo(6, 12, 9, 13),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(9.5, 18)
            ..lineTo(14, 7)
            ..lineTo(18.5, 18),
          pen,
        );
        line(11, 15, 17, 15);
      case ToolGlyph.backup:
        canvas.drawPath(
          Path()
            ..moveTo(6, 14)
            ..cubicTo(0, 14, 0, 6.5, 5, 6.5)
            ..cubicTo(7, 0.5, 15, 2, 15.4, 7)
            ..cubicTo(20, 8, 19, 14, 14, 14),
          pen,
        );
        line(10, 18, 10, 9);
        canvas.drawPath(
          Path()
            ..moveTo(7, 12)
            ..lineTo(10, 9)
            ..lineTo(13, 12),
          pen,
        );
      case ToolGlyph.keyboard:
        box(1, 4, 18, 12, 2);
        for (final x in [5.0, 10.0, 15.0]) {
          line(x - 0.5, 8, x + 0.5, 8);
        }
        line(6, 12, 14, 12);
      case ToolGlyph.developer:
        canvas.drawPath(
          Path()
            ..moveTo(6, 6)
            ..lineTo(2, 10)
            ..lineTo(6, 14)
            ..moveTo(14, 6)
            ..lineTo(18, 10)
            ..lineTo(14, 14),
          pen,
        );
        line(12, 3, 8, 17);
      case ToolGlyph.about:
        circle(10, 10, 8);
        line(10, 6, 10, 6.4);
        line(10, 9.5, 10, 14);
    }
  }

  @override
  bool shouldRepaint(ToolIconPainter oldDelegate) => oldDelegate.glyph != glyph || oldDelegate.color != color;
}
