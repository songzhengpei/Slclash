part of 'dns.dart';

class _DnsPresetIcon extends CustomPainter {
  const _DnsPresetIcon(this.field, this.color);
  final _DnsField field;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    void line(double x, double y, double a, double b) =>
        canvas.drawLine(Offset(x, y), Offset(a, b), pen);
    void circle(double x, double y, double r) =>
        canvas.drawCircle(Offset(x, y), r, pen);
    void box(double x, double y, double w, double h) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        const Radius.circular(2),
      ),
      pen,
    );
    void draw(Path path) => canvas.drawPath(path, pen);
    switch (field) {
      case _DnsField.status:
        canvas.drawArc(
          const Rect.fromLTWH(2.5, 2.5, 15, 15),
          -1,
          5.14,
          false,
          pen,
        );
        line(10, 1.5, 10, 9);
      case _DnsField.listen:
        circle(10, 10, 1.5);
        for (final r in [5.0, 8.5]) {
          canvas.drawArc(
            Rect.fromCircle(center: const Offset(10, 10), radius: r),
            -.8,
            1.6,
            false,
            pen,
          );
          canvas.drawArc(
            Rect.fromCircle(center: const Offset(10, 10), radius: r),
            2.34,
            1.6,
            false,
            pen,
          );
        }
      case _DnsField.ipv6:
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
      case _DnsField.respectRules:
        for (final y in [5.0, 13.0]) {
          draw(
            Path()
              ..moveTo(2, y)
              ..lineTo(4, y + 2)
              ..lineTo(8, y - 2),
          );
          line(11, y, 18, y);
        }
      case _DnsField.preferH3:
        draw(
          Path()
            ..moveTo(11.5, 1.5)
            ..lineTo(3, 11)
            ..lineTo(9, 11)
            ..lineTo(8.5, 18.5)
            ..lineTo(17, 9)
            ..lineTo(11, 9)
            ..close(),
        );
      case _DnsField.useHosts:
        box(3.5, 2, 13, 16);
        for (final y in [6.0, 10.0, 14.0]) {
          line(7, y, y == 14 ? 10 : 13, y);
        }
      case _DnsField.useSystemHosts:
        box(2, 3, 16, 11);
        line(6, 17, 14, 17);
        line(10, 14, 10, 17);
        line(6, 7, 14, 7);
        line(6, 10, 10, 10);
      case _DnsField.dnsMode:
        for (final (x, y) in [(6.0, 6.0), (14.0, 14.0)]) {
          circle(x, y, 2.3);
          line(2, y, x - 2.3, y);
          line(x + 2.3, y, 18, y);
        }
      case _DnsField.fakeIpRange:
      case _DnsField.ipcidr:
        draw(
          Path()
            ..moveTo(6, 3)
            ..lineTo(2, 3)
            ..lineTo(2, 17)
            ..lineTo(6, 17)
            ..moveTo(14, 3)
            ..lineTo(18, 3)
            ..lineTo(18, 17)
            ..lineTo(14, 17),
        );
        if (field == _DnsField.ipcidr) {
          line(8, 14, 12, 6);
        } else {
          for (final x in [6.5, 10.0, 13.5]) {
            circle(x, 10, .35);
          }
        }
      case _DnsField.fakeIpFilter:
        draw(
          Path()
            ..moveTo(2, 3)
            ..lineTo(18, 3)
            ..lineTo(12, 10)
            ..lineTo(12, 16)
            ..lineTo(8, 18)
            ..lineTo(8, 10)
            ..close(),
        );
      case _DnsField.defaultNameserver:
      case _DnsField.nameserver:
      case _DnsField.fallback:
        for (final y in [2.5, 11.5]) {
          box(2, y, 16, 6);
          line(5.3, y + 3, 6.1, y + 3);
          if (field == _DnsField.defaultNameserver ||
              (field == _DnsField.nameserver) == (y < 10)) {
            line(12, y + 3, 14.7, y + 3);
          }
        }
      case _DnsField.proxyServerNameserver:
        circle(10, 4, 2.5);
        circle(4, 15, 2.5);
        circle(16, 15, 2.5);
        draw(
          Path()
            ..moveTo(4, 12.5)
            ..lineTo(4, 9.5)
            ..lineTo(16, 9.5)
            ..lineTo(16, 12.5),
        );
        line(10, 6.5, 10, 9.5);
      case _DnsField.nameserverPolicy:
        circle(4, 10, 2);
        draw(
          Path()
            ..moveTo(6, 10)
            ..lineTo(10, 10)
            ..lineTo(10, 5)
            ..lineTo(17, 5)
            ..moveTo(10, 10)
            ..lineTo(10, 15)
            ..lineTo(17, 15),
        );
        for (final y in [5.0, 15.0]) {
          draw(
            Path()
              ..moveTo(15, y - 2)
              ..lineTo(17, y)
              ..lineTo(15, y + 2),
          );
        }
      case _DnsField.geoip:
        draw(
          Path()
            ..moveTo(10, 18)
            ..cubicTo(7, 15, 3.5, 11, 3.5, 8)
            ..cubicTo(3.5, -.3, 16.5, -.3, 16.5, 8)
            ..cubicTo(16.5, 11, 13, 15, 10, 18)
            ..close(),
        );
        circle(10, 8, 2.4);
      case _DnsField.geoipCode:
        line(4, 2, 4, 18);
        draw(
          Path()
            ..moveTo(4, 3)
            ..quadraticBezierTo(7, 1, 11, 3)
            ..quadraticBezierTo(14, 5, 17, 3)
            ..lineTo(17, 11)
            ..quadraticBezierTo(14, 13, 11, 11)
            ..quadraticBezierTo(7, 9, 4, 11),
        );
      case _DnsField.geosite:
      case _DnsField.domain:
        circle(10, 10, 8);
        line(2, 10, 18, 10);
        if (field == _DnsField.domain) {
          canvas.drawOval(const Rect.fromLTWH(6.5, 2, 7, 16), pen);
        } else {
          line(10, 2, 10, 18);
          line(4, 5.5, 16, 5.5);
          line(4, 14.5, 16, 14.5);
        }
    }
  }

  @override
  bool shouldRepaint(_DnsPresetIcon oldDelegate) =>
      oldDelegate.color != color || oldDelegate.field != field;
}
