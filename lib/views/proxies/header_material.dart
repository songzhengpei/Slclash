import 'dart:ui' as ui;

import 'package:fl_clash/common/iterable.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter/material.dart';

enum HeaderMaterial {
  solid,
  frost,
  glass,
  clear;

  bool get protectsActions => this == glass || this == clear;

  double tint(bool dark) => switch (this) {
    solid => 1,
    frost => dark ? .82 : .78,
    glass => dark ? .60 : .52,
    clear => SurgeGlass.tint(dark),
  };

  static final _frost = ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12);

  ui.ImageFilter get filter => this == frost ? _frost : SurgeGlass.filter;
}

typedef HeaderPosition = ({int index, double push, double reveal});

// Layout offsets start at the first group, after the ListView padding.
// Keep the duplicate opaque until its original has scrolled out of view.
HeaderPosition? pinnedHeaderPosition(
  List<double> offsets,
  double pixels,
  double height,
) {
  final y = pixels - 16;
  final index = offsets.findInterval(y);
  if (index < 0 || y <= offsets[index] + .5) return null;
  final next = index + 1 < offsets.length
      ? offsets[index + 1]
      : double.infinity;
  return (
    index: index,
    push: (y + height - next).clamp(0.0, height),
    reveal: ((y - offsets[index] - height) / 16).clamp(0.0, 1.0),
  );
}

class HeaderSurface extends StatelessWidget {
  const HeaderSurface({
    super.key,
    required this.material,
    required this.card,
    required this.background,
    required this.radius,
    required this.reveal,
    this.horizontalInset = 16,
    required this.child,
  });

  final HeaderMaterial material;
  final Color card;
  final Color background;
  final BorderRadius radius;
  final double reveal;
  final double horizontalInset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = EdgeInsets.symmetric(horizontal: horizontalInset);
    final header = Padding(padding: inset, child: child);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final alpha = 1 - reveal * (1 - material.tint(dark));
    final tint = ColoredBox(color: card.withValues(alpha: alpha));
    return Stack(
      fit: StackFit.expand,
      children: [
        if (material == HeaderMaterial.solid)
          ColoredBox(color: background)
        else
          CustomPaint(painter: _OutsideHeader(background, radius, inset)),
        Padding(
          padding: inset,
          child: material == HeaderMaterial.solid
              ? null
              : ClipRRect(
                  borderRadius: radius,
                  child: reveal == 0
                      ? tint
                      : BackdropFilter(filter: material.filter, child: tint),
                ),
        ),
        header,
      ],
    );
  }
}

class _OutsideHeader extends CustomPainter {
  const _OutsideHeader(this.color, this.radius, this.inset);
  final Color color;
  final BorderRadius radius;
  final EdgeInsets inset;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect)
        ..addRRect(radius.toRRect(inset.deflateRect(rect))),
      Paint()..color = color,
    );
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_OutsideHeader old) =>
      color != old.color || radius != old.radius || inset != old.inset;
}

class HeaderActionShield extends StatelessWidget {
  const HeaderActionShield({
    super.key,
    required this.height,
    required this.enabled,
    required this.card,
    required this.child,
  });

  final double height;
  final bool enabled;
  final Color card;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Positioned(
        left: 0,
        right: 0,
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: card.withValues(
              alpha: enabled ? SurgeGlass.shieldOpacity : 0,
            ),
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
      ),
      child,
    ],
  );
}
