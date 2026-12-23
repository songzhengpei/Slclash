import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:flutter/material.dart';

/// Full-size independent targets over one static, neutral surface.
class ProxyToolbar extends StatelessWidget {
  const ProxyToolbar({super.key, required this.onSettings, this.onProviders});
  final VoidCallback onSettings;
  final VoidCallback? onProviders;
  @override
  Widget build(BuildContext context) {
    return SurgeManagementToolbar(
      label: context.appLocalizations.settings,
      onManage: onSettings,
      showSliders: true,
      leading: onProviders != null
          ? (ink) => ManagementButton(
              tooltip: context.appLocalizations.providers,
              icon: CustomPaint(
                size: const Size.square(20),
                painter: _ProviderLayers(ink),
              ),
              onTap: onProviders,
            )
          : null,
    );
  }
}

class _ProviderLayers extends CustomPainter {
  const _ProviderLayers(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final layers = Path()
      ..moveTo(10, 1.5)
      ..lineTo(19, 6)
      ..lineTo(10, 10.5)
      ..lineTo(1, 6)
      ..close();
    for (final y in [10.0, 14.0]) {
      layers
        ..moveTo(1, y)
        ..lineTo(10, y + 4.5)
        ..lineTo(19, y);
    }
    canvas.drawPath(layers, stroke);
  }

  @override
  bool shouldRepaint(_ProviderLayers oldDelegate) => oldDelegate.color != color;
}

class ProxyColumnGlyph extends CustomPainter {
  const ProxyColumnGlyph(this.columns, this.color);

  final int columns;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = size.height / 2 + (i - 1) * 5.25;
      if (columns == 1) {
        canvas.drawCircle(Offset(1.2, y), 1.15, paint);
        canvas.drawLine(Offset(5.4, y), Offset(size.width - 1, y), paint);
      } else {
        canvas.drawLine(Offset(0, y), Offset(size.width / 2 - 2.6, y), paint);
        canvas.drawLine(
          Offset(size.width / 2 + 2.6, y),
          Offset(size.width, y),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(ProxyColumnGlyph oldDelegate) =>
      columns != oldDelegate.columns || color != oldDelegate.color;
}
