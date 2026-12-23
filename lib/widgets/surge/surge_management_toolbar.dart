import 'dart:math' as math;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const bool useR35 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R35');

BoxDecoration managementSurfaceDecoration(BuildContext context) {
  final surge = SurgeTheme.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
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
  );
}

class SurgeManagementToolbar extends StatelessWidget {
  const SurgeManagementToolbar({
    super.key,
    required this.label,
    this.onManage,
    this.menu,
    this.leading,
    this.showSliders = true,
  }) : assert((onManage == null) != (menu == null));

  final String label;
  final VoidCallback? onManage;
  final Widget? menu;
  final Widget Function(Color)? leading;
  final bool showSliders;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = surge.textPrimary.withValues(alpha: dark ? .86 : .76);

    final action = ManagementButton(
      tooltip: label,
      icon: showSliders && onManage != null
          ? CustomPaint(
              size: const Size.square(20),
              painter: ManagementSliders(ink),
            )
          : SlIcon(SurgeIcons.moreVertical, size: 21, color: ink),
      onTap: onManage,
      popup: menu,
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
              decoration: managementSurfaceDecoration(context),
            ),
          ),
          if (leading != null)
            SizedBox(
              width: surge.spacing.hairline,
              height: 16,
              child: ColoredBox(
                color: surge.textPrimary.withValues(alpha: dark ? .22 : .16),
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [if (leading != null) leading!(ink), action],
          ),
        ],
      ),
    );
  }
}

class ManagementButton extends StatelessWidget {
  const ManagementButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.enabled = true,
    this.onTap,
    this.popup,
  }) : assert((onTap == null) != (popup == null));

  final String tooltip;
  final Widget icon;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget? popup;

  @override
  Widget build(BuildContext context) {
    Widget button(VoidCallback onTap) => Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: SurgePressable(
        semanticLabel: tooltip,
        enabled: enabled,
        onTap: onTap,
        compact: true,
        scaleFeedback: false,
        borderRadius: BorderRadius.circular(18),
        overlayInsets: const EdgeInsets.all(-6),
        overlayOpacity: .065,
        child: SizedBox.square(dimension: 48, child: Center(child: icon)),
      ),
    );

    if (onTap != null) return button(onTap!);
    return CommonPopupBox(
      popup: popup!,
      targetBuilder: (open) => button(() {
        // CommonPopupRoute adds its SafeArea and shifts the anchor up 8.
        // From the target top: 24 to centre + 19 radius + 4 clear space.
        final overlay = Navigator.of(context).overlay!;
        final safeTop = MediaQuery.paddingOf(overlay.context).top;
        open(offset: Offset(0, 24 + 19 + 4 + 8 - safeTop));
      }),
    );
  }
}

class ManagementSync extends CustomPainter {
  const ManagementSync(this.color, {this.complete = false});

  final Color color;
  final bool complete;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (complete) {
      canvas.drawPath(
        Path()
          ..moveTo(3, 10.4)
          ..lineTo(7.8, 15)
          ..lineTo(17, 5.4),
        ink,
      );
      return;
    }
    // Two matching shoulders, with each arrow tangent to its own arc.
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final arc = Path()
      ..addArc(
        Rect.fromCircle(center: Offset.zero, radius: 7.4),
        -math.pi + .32,
        math.pi - .64,
      )
      ..relativeMoveTo(-3.9, -1.15)
      ..relativeLineTo(3.9, 1.15)
      ..relativeLineTo(1.15, -3.9);
    canvas.drawPath(arc, ink);
    canvas.rotate(math.pi);
    canvas.drawPath(arc, ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ManagementSync oldDelegate) =>
      oldDelegate.color != color || oldDelegate.complete != complete;
}

class ManagementSliders extends CustomPainter {
  const ManagementSliders(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    for (final knob in const [
      Offset(6.5, 4.5),
      Offset(13.5, 10),
      Offset(6.5, 15.5),
    ]) {
      canvas.drawLine(Offset(2, knob.dy), Offset(18, knob.dy), ink);
      canvas.drawCircle(knob, 2.05, ink);
    }
  }

  @override
  bool shouldRepaint(ManagementSliders oldDelegate) =>
      oldDelegate.color != color;
}
