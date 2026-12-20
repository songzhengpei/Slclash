import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const bool heroIdentityEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_HERO_IDENTITY');

enum HeroLinkState { idle, changing, active, paused, failed }

/// The first pass and the header light peak together at 1.2 seconds.
const heroSweepDuration = Duration(milliseconds: 2400);
const heroSignalCycle = Duration(milliseconds: 4000);

/// Precision 06 fork glyph representing VPN link ownership.
///
/// Draws the bare round-cap/round-join fork glyph — no glass disc, rim or
/// radial highlight — scaled to fill [height] (default 40 dp). The five
/// [HeroLinkState] phases are told apart by the glyph's own geometry
/// (break /贯通 / double bar / X / triple dot), never by colour alone.
class HeroIdentityMark extends StatelessWidget {
  const HeroIdentityMark({
    super.key,
    required this.state,
    required this.ink,
    this.height = 40,
    this.luminous = false,
    this.pauseOnPath = false,
  });

  final HeroLinkState state;
  final Color ink;
  final double height;
  final bool luminous;
  final bool pauseOnPath;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: height,
      child: CustomPaint(
        painter: _MedallionPainter(
          state: state,
          ink: ink,
          luminous: luminous,
          pauseOnPath: pauseOnPath,
        ),
      ),
    );
  }
}

class _MedallionPainter extends CustomPainter {
  const _MedallionPainter({
    required this.state,
    required this.ink,
    required this.luminous,
    required this.pauseOnPath,
  });

  final HeroLinkState state;
  final Color ink;
  final bool luminous;
  final bool pauseOnPath;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;

    // The glyph replaces the former glass medallion: it is scaled to fill the
    // box (~78 % of the width) and centred on its own bounding box instead of
    // sitting inside a 28 dp disc.
    const glyphCenter = Offset(13.65, 12.9);
    final scale = side / 22.6;
    final center = Offset(size.width / 2, size.height / 2);

    canvas.save();
    canvas.translate(
      center.dx - glyphCenter.dx * scale,
      center.dy - glyphCenter.dy * scale,
    );
    canvas.scale(scale);

    const origin = Offset(6.8, 14.0);
    const fork = Offset(11.6, 14.0);
    const upperY = 9.0;
    const lowerY = 19.2;
    const tipX = 21.0;

    final primaryStroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final secondaryStroke = Paint()
      ..color = ink.withValues(alpha: luminous ? 0.42 : 0.34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final dotPaint = Paint()..color = ink;

    // Lower muted branch.
    final lowerPath = Path()
      ..moveTo(fork.dx, fork.dy)
      ..cubicTo(14.5, fork.dy, 14.8, lowerY, 17.6, lowerY)
      ..lineTo(20.6, lowerY);
    canvas.drawPath(lowerPath, secondaryStroke);

    // Upper primary branch (state-specific geometry).
    final upperPath = Path()
      ..moveTo(origin.dx, origin.dy)
      ..lineTo(fork.dx, fork.dy);

    switch (state) {
      case HeroLinkState.active:
        upperPath
          ..cubicTo(14.4, fork.dy, 14.6, upperY, 17.4, upperY)
          ..lineTo(tipX, upperY)
          ..moveTo(tipX - 2.6, upperY - 2.4)
          ..lineTo(tipX, upperY)
          ..lineTo(tipX - 2.6, upperY + 2.4);
      case HeroLinkState.idle:
        // Open / broken upper branch communicating disconnected link.
        upperPath
          ..cubicTo(13.2, fork.dy, 13.7, 12.6, 14.3, 11.4)
          ..moveTo(17.5, upperY)
          ..lineTo(tipX, upperY)
          ..moveTo(tipX - 2.4, upperY - 2.2)
          ..lineTo(tipX, upperY)
          ..lineTo(tipX - 2.4, upperY + 2.2);
      case HeroLinkState.paused when pauseOnPath:
        // The double bar is centred on the adjoining strip.
        upperPath
          ..cubicTo(14.4, fork.dy, 14.6, upperY, 17.4, upperY)
          ..lineTo(tipX, upperY);
      case HeroLinkState.paused:
      case HeroLinkState.changing:
      case HeroLinkState.failed:
        upperPath.cubicTo(13.2, fork.dy, 13.6, 12.7, 14.1, 11.6);
    }
    canvas.drawPath(upperPath, primaryStroke);

    // Origin node dot (+ subtle luminous halo when active).
    if (state == HeroLinkState.active) {
      canvas.drawCircle(
        origin,
        3.4,
        Paint()..color = ink.withValues(alpha: luminous ? 0.28 : 0.18),
      );
    }
    canvas.drawCircle(
      origin,
      state == HeroLinkState.active ? 1.85 : 1.65,
      dotPaint,
    );

    // State-specific terminal cue.
    switch (state) {
      case HeroLinkState.changing:
        for (final x in const [16.2, 18.8, 21.4]) {
          canvas.drawCircle(Offset(x, 9.6), 1.05, dotPaint);
        }
      case HeroLinkState.paused:
        if (pauseOnPath) break;
        for (final x in const [16.5, 19.7]) {
          canvas.drawLine(
            Offset(x, 7.2),
            Offset(x, 12.4),
            primaryStroke..strokeWidth = 1.9,
          );
        }
      case HeroLinkState.failed:
        const cx = 19.0;
        const cy = 9.5;
        const arm = 2.1;
        canvas.drawLine(
          const Offset(cx - arm, cy - arm),
          const Offset(cx + arm, cy + arm),
          primaryStroke..strokeWidth = 1.8,
        );
        canvas.drawLine(
          const Offset(cx + arm, cy - arm),
          const Offset(cx - arm, cy + arm),
          primaryStroke..strokeWidth = 1.8,
        );
      case HeroLinkState.active:
      case HeroLinkState.idle:
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_MedallionPainter oldDelegate) =>
      state != oldDelegate.state ||
      ink != oldDelegate.ink ||
      luminous != oldDelegate.luminous ||
      pauseOnPath != oldDelegate.pauseOnPath;
}
