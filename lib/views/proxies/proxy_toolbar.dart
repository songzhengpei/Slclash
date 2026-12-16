import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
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
  }) : onProviders = null,
       onSettings = null;

  const ProxyToolbar.sheets({
    super.key,
    required VoidCallback this.onSettings,
    this.onProviders,
    this.wrapMore,
  }) : columns = 1,
       overflow = null,
       onSwitch = null;

  final int columns;
  final SlAppBarOverflowAction? overflow;
  final VoidCallback? onSwitch;
  final VoidCallback? onProviders;
  final VoidCallback? onSettings;
  final Widget Function(Widget)? wrapMore;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = surge.textPrimary.withValues(alpha: dark ? .86 : .76);
    final target = columns == 2 ? 1 : 2;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final label = zh
        ? (target == 1 ? '切换到单列' : '切换到双列')
        : '${context.appLocalizations.columns} · $target';
    Widget button(String tooltip, Widget icon, VoidCallback onTap) => Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: SurgePressable(
        semanticLabel: tooltip,
        onTap: onTap,
        compact: true,
        scaleFeedback: false,
        borderRadius: BorderRadius.circular(18),
        overlayInsets: const EdgeInsets.all(-6),
        overlayOpacity: .065,
        child: SizedBox.square(dimension: 48, child: Center(child: icon)),
      ),
    );
    final moreIcon = Icon(SurgeIcons.moreVertical, size: 21, color: ink);
    final more = onSettings != null
        ? button(context.appLocalizations.settings, moreIcon, onSettings!)
        : CommonPopupBox(
            popup: overflow!.popup,
            targetBuilder: (open) => button(overflow!.tooltip, moreIcon, () {
              // CommonPopupRoute adds its SafeArea and shifts the anchor up 8.
              // From the target top: 24 to centre + 19 radius + 4 clear space.
              final overlay = Navigator.of(context).overlay!;
              final safeTop = MediaQuery.paddingOf(overlay.context).top;
              open(offset: Offset(0, 24 + 19 + 4 + 8 - safeTop));
            }),
          );
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 5,
            right: 5,
            height: 38,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(19),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    surge.textPrimary.withValues(alpha: dark ? .105 : .024),
                    surge.textPrimary.withValues(alpha: dark ? .065 : .06),
                  ],
                ),
                border: Border.all(
                  color: surge.textPrimary.withValues(alpha: dark ? .14 : .085),
                  width: surge.spacing.hairline,
                ),
              ),
            ),
          ),
          if (onSwitch != null || onProviders != null)
            SizedBox(
              width: surge.spacing.hairline,
              height: 16,
              child: ColoredBox(
                color: surge.textPrimary.withValues(alpha: dark ? .22 : .16),
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onProviders != null)
                button(
                  context.appLocalizations.providers,
                  CustomPaint(
                    size: const Size.square(20),
                    painter: _ProviderLayers(ink),
                  ),
                  onProviders!,
                )
              else if (onSwitch != null)
                button(
                  label,
                  CustomPaint(
                    size: const Size(18, 16),
                    painter: ProxyColumnGlyph(target, ink),
                  ),
                  onSwitch!,
                ),
              wrapMore?.call(more) ?? more,
            ],
          ),
        ],
      ),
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
