import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Full-size independent targets over one static, neutral surface.
class ProxyToolbar extends StatelessWidget {
  const ProxyToolbar({
    super.key,
    required this.columns,
    required this.overflow,
    this.onSwitch,
    this.wrapMore,
  }) : showSliders = false,
       onProviders = null,
       onSettings = null;

  const ProxyToolbar.sheets({
    super.key,
    required VoidCallback this.onSettings,
    this.onProviders,
    this.showSliders = useR35,
    this.wrapMore,
  }) : columns = 1,
       overflow = null,
       onSwitch = null;

  final bool showSliders;
  final int columns;
  final SlAppBarOverflowAction? overflow;
  final VoidCallback? onSwitch;
  final VoidCallback? onProviders;
  final VoidCallback? onSettings;
  final Widget Function(Widget)? wrapMore;

  @override
  Widget build(BuildContext context) {
    final target = columns == 2 ? 1 : 2;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final label = zh
        ? (target == 1 ? '切换到单列' : '切换到双列')
        : '${context.appLocalizations.columns} · $target';
    return SurgeManagementToolbar(
      label: overflow?.tooltip ?? context.appLocalizations.settings,
      onManage: onSettings,
      menu: overflow?.popup,
      showSliders: showSliders,
      wrapAction: wrapMore,
      leading: onProviders != null
          ? (ink) => ManagementButton(
              tooltip: context.appLocalizations.providers,
              icon: CustomPaint(
                size: const Size.square(20),
                painter: _ProviderLayers(ink),
              ),
              onTap: onProviders,
            )
          : onSwitch != null
          ? (ink) => ManagementButton(
              tooltip: label,
              icon: CustomPaint(
                size: const Size(18, 16),
                painter: ProxyColumnGlyph(target, ink),
              ),
              onTap: onSwitch,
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
