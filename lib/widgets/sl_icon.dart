import 'dart:math' as math;
import 'dart:ui' show PictureRecorder;

import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

part 'sl_icon_network.dart';
part 'sl_icon_detail.dart';

const useR49 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R49');

typedef _Glyph = bool Function(Canvas, IconData, Color, Color?, Brightness);

class SlIcon extends Icon {
  const SlIcon(
    super.icon, {
    super.key,
    super.size,
    super.fill,
    super.weight,
    super.grade,
    super.opticalSize,
    super.color,
    super.shadows,
    super.semanticLabel,
    super.textDirection,
    super.applyTextScaling,
    super.blendMode,
    super.fontWeight,
    this.duotone,
    this.renewal = useR49,
  });
  final bool? duotone;
  final bool renewal;

  // Resolve a glyph once, using the actual painters as the source of truth.
  // No display lists, theme data or raster images are retained.
  static final _glyphs = <IconData, _Glyph?>{};
  static _Glyph? _resolve(IconData icon) => _glyphs.putIfAbsent(icon, () {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    try {
      for (final draw in [_paintAction, _paintNetwork, _paintDetail]) {
        if (draw(canvas, icon, Colors.black, null, Brightness.light)) {
          return draw;
        }
      }
      return null;
    } finally {
      recorder.endRecording().dispose();
    }
  });
  static bool supports(IconData icon) => _resolve(icon) != null;

  @override
  Widget build(BuildContext context) {
    final glyph = icon;
    if (!renewal || (kReleaseMode && !useR49) || glyph == null) {
      return super.build(context);
    }
    final draw = _resolve(glyph);
    if (draw == null) return super.build(context);
    final theme = IconTheme.of(context);
    // Preserve explicitly requested font effects that a vector path cannot reproduce.
    if ((shadows ?? theme.shadows)?.isNotEmpty == true ||
        (blendMode != null && blendMode != BlendMode.srcOver)) {
      return super.build(context);
    }
    final base = size ?? theme.size ?? kDefaultFontSize;
    final side = (applyTextScaling ?? theme.applyTextScaling ?? false)
        ? MediaQuery.textScalerOf(context).scale(base)
        : base;
    final colorIn = color ?? theme.color!;
    final ink = colorIn.withValues(alpha: colorIn.a * (theme.opacity ?? 1));
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final chroma =
        math.max(ink.r, math.max(ink.g, ink.b)) -
        math.min(ink.r, math.min(ink.g, ink.b));
    final allow =
        duotone != false &&
        ink.a >= .56 &&
        chroma < .12 &&
        (dark ? ink.g > .42 : ink.g < .65);
    final accent = allow
        ? (dark ? const Color(0xff5ed9bd) : const Color(0xff198d79)).withValues(
            alpha: ink.a,
          )
        : null;
    final rtl =
        glyph.matchTextDirection &&
        (textDirection ?? Directionality.of(context)) == TextDirection.rtl;
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: side,
          child: Center(
            child: CustomPaint(
              size: Size.square(side),
              painter: _SlIconPainter(
                draw,
                glyph,
                ink,
                accent,
                brightness,
                rtl,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlIconPainter extends CustomPainter {
  const _SlIconPainter(
    this.draw,
    this.icon,
    this.ink,
    this.accent,
    this.brightness,
    this.rtl,
  );
  final _Glyph draw;
  final IconData icon;
  final Color ink;
  final Color? accent;
  final Brightness brightness;
  final bool rtl;
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.save();
    canvas.translate(
      (size.width + (rtl ? side : -side)) / 2,
      (size.height - side) / 2,
    );
    canvas.scale((rtl ? -side : side) / 24, side / 24);
    draw(canvas, icon, ink, accent, brightness);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SlIconPainter old) =>
      icon != old.icon ||
      ink != old.ink ||
      accent != old.accent ||
      brightness != old.brightness ||
      rtl != old.rtl;
}

bool _paintAction(
  Canvas c,
  IconData icon,
  Color ink,
  Color? accent,
  Brightness brightness,
) {
  final pen = Paint()
    ..color = ink
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  void line(double x, double y, double u, double v) =>
      c.drawLine(Offset(x, y), Offset(u, v), pen);
  void path(List<double> points) {
    final p = Path()..moveTo(points[0], points[1]);
    for (var i = 2; i < points.length; i += 2) {
      p.lineTo(points[i], points[i + 1]);
    }
    c.drawPath(p, pen);
  }

  void box(double x, double y, double u, double v, [double r = 2]) =>
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(x, y, u, v), Radius.circular(r)),
        pen,
      );
  void circle(double x, double y, double r) =>
      c.drawCircle(Offset(x, y), r, pen);
  void dot(double x, double y, [double r = 1.25]) =>
      c.drawCircle(Offset(x, y), r, Paint()..color = ink);
  void arc(double x, double y, double radius, double start, double sweep) =>
      c.drawArc(
        Rect.fromCircle(center: Offset(x, y), radius: radius),
        start * math.pi,
        sweep * math.pi,
        false,
        pen,
      );
  void tick() => path(const [7.5, 12, 10.5, 15, 16.7, 8.8]);
  void bang() {
    line(12, 8, 12, 13);
    dot(12, 16.5, 1.1);
  }

  void cloud() {
    c.drawPath(
      Path()
        ..moveTo(5, 17.5)
        ..cubicTo(.6, 16, .7, 9.7, 5.6, 9)
        ..cubicTo(6.7, .7, 18, .9, 18.8, 8.9)
        ..cubicTo(24.1, 9.6, 24, 16.3, 19, 17.5),
      pen,
    );
  }

  switch (icon) {
    case SurgeIcons.add:
      line(4, 12, 20, 12);
      line(12, 4, 12, 20);
    case SurgeIcons.remove:
      line(4, 12, 20, 12);
    case SurgeIcons.close:
      line(5.5, 5.5, 18.5, 18.5);
      line(18.5, 5.5, 5.5, 18.5);
    case SurgeIcons.back:
      path(const [11, 4.5, 3.5, 12, 11, 19.5]);
      line(4, 12, 20.5, 12);
    case SurgeIcons.forward:
      path(const [8, 4, 16, 12, 8, 20]);
    case SurgeIcons.arrowUp:
      path(const [5, 11, 12, 4, 19, 11]);
      line(12, 4, 12, 20);
    case SurgeIcons.arrowDown:
      path(const [5, 13, 12, 20, 19, 13]);
      line(12, 4, 12, 20);
    case SurgeIcons.chevronRight:
      path(const [9, 6.5, 14.5, 12, 9, 17.5]);
    case SurgeIcons.expand:
    case SurgeIcons.down:
    case SurgeIcons.expandMore:
      path(const [6, 9, 12, 15, 18, 9]);
    case SurgeIcons.collapse:
    case SurgeIcons.expandLess:
      path(const [6, 15, 12, 9, 18, 15]);
    case SurgeIcons.search:
      circle(10.3, 10.3, 7.1);
      line(15.5, 15.5, 21, 21);
    case SurgeIcons.menu:
      for (final y in const [5.5, 12.0, 18.5]) {
        line(3, y, 21, y);
      }
    case SurgeIcons.more:
      for (final x in const [5.5, 12.0, 18.5]) {
        dot(x, 12, 1.65);
      }
    case SurgeIcons.moreVertical:
      for (final y in const [5.5, 12.0, 18.5]) {
        dot(12, y, 1.65);
      }
    case SurgeIcons.confirm:
      path(const [3.5, 12.5, 9, 18, 20.5, 6.5]);
    case SurgeIcons.selectAll:
    case SurgeIcons.deselect:
      path(const [3, 8, 3, 4, 7, 4]);
      path(const [17, 4, 21, 4, 21, 8]);
      path(const [3, 16, 3, 20, 7, 20]);
      path(const [17, 20, 21, 20, 21, 16]);
      if (icon == SurgeIcons.selectAll) {
        tick();
      } else {
        line(9, 9, 15, 15);
        line(15, 9, 9, 15);
      }
    case SurgeIcons.save:
      path(const [4, 3, 16, 3, 21, 8, 21, 21, 3, 21, 3, 3, 4, 3]);
      path(const [8, 3, 8, 9, 15, 9, 15, 3]);
      path(const [7, 21, 7, 14, 17, 14, 17, 21]);
    case SurgeIcons.copy:
      box(8, 8, 21, 21, 2.6);
      c.drawPath(
        Path()
          ..moveTo(4.5, 16)
          ..quadraticBezierTo(2.8, 15.8, 2.8, 14)
          ..lineTo(2.8, 5.2)
          ..quadraticBezierTo(2.8, 2.8, 5.2, 2.8)
          ..lineTo(14, 2.8)
          ..quadraticBezierTo(16, 2.8, 16, 4.6),
        pen,
      );
    case SurgeIcons.paste:
      box(8.5, 2.5, 15.5, 7, 1.4);
      path(const [8.5, 5, 4, 5, 4, 21, 20, 21, 20, 5, 15.5, 5]);
      line(8.5, 12, 15.5, 12);
      line(8.5, 16, 13, 16);
    case SurgeIcons.edit:
    case SurgeIcons.editFilled:
      path(const [3.5, 20.5, 4.8, 15, 16.8, 3, 21, 7.2, 9, 19.2, 3.5, 20.5]);
      line(14, 6, 18, 10);
    case SurgeIcons.delete:
    case SurgeIcons.deleteAll:
      final all = icon == SurgeIcons.deleteAll;
      if (all) {
        c.save();
        c.translate(-1, 1);
        c.scale(.78, .9);
      }
      line(3.5, 6, 20.5, 6);
      path(const [9, 6, 9, 3, 15, 3, 15, 6]);
      path(const [5.5, 6, 6.5, 21, 17.5, 21, 18.5, 6]);
      line(10, 10, 10, 17);
      line(14, 10, 14, 17);
      if (all) {
        c.restore();
        line(16, 11, 22, 11);
        line(16, 15, 20, 15);
        line(16, 19, 18, 19);
      }
    case SurgeIcons.refresh:
    case SurgeIcons.replay:
    case SurgeIcons.loading:
      if (icon == SurgeIcons.replay) {
        c.save();
        c.translate(24, 0);
        c.scale(-1, 1);
      }
      arc(12, 12, 8, .04, 1.81);
      path(const [19.3, 3.5, 19.3, 8.6, 14.2, 8.6]);
      if (icon == SurgeIcons.replay) c.restore();
    case SurgeIcons.sync:
      arc(12, 12, 8, 1.1, .85);
      arc(12, 12, 8, .1, .85);
      path(const [15.7, 8.5, 20, 11, 21.5, 6.3]);
      path(const [8.3, 15.5, 4, 13, 2.5, 17.7]);
    case SurgeIcons.providerDownload:
      cloud();
      line(12, 10, 12, 21);
      path(const [8, 17, 12, 21, 16, 17]);
    case SurgeIcons.cloudSync:
      cloud();
      path(const [8, 14, 8, 20, 5.7, 17.7]);
      path(const [16, 20, 16, 12, 13.7, 14.3]);
    case SurgeIcons.verticalAlignBottom:
      line(4, 21, 20, 21);
      line(12, 3, 12, 16);
      path(const [6, 10, 12, 16, 18, 10]);
    case SurgeIcons.download:
    case SurgeIcons.upload:
    case SurgeIcons.uploadFile:
    case SurgeIcons.share:
      if (icon == SurgeIcons.download) {
        path(const [6.5, 10, 12, 15.5, 17.5, 10]);
        line(12, 3, 12, 15);
      } else {
        path(const [6.5, 8.5, 12, 3, 17.5, 8.5]);
        line(12, 3, 12, 15);
      }
      final edge = icon == SurgeIcons.share || icon == SurgeIcons.uploadFile
          ? 11.5
          : 16;
      path([4, edge.toDouble(), 4, 20, 20, 20, 20, edge.toDouble()]);
    case SurgeIcons.openInNew:
      path(const [10, 4, 4, 4, 4, 20, 20, 20, 20, 14]);
      path(const [13, 3.5, 20.5, 3.5, 20.5, 11]);
      line(20, 4, 10, 14);
    case SurgeIcons.filter:
      path(const [3, 4, 21, 4, 14, 12, 14, 19, 10, 21, 10, 12, 3, 4]);
    case SurgeIcons.tune:
      for (final p in const [Offset(8, 5.5), Offset(16, 12), Offset(8, 18.5)]) {
        line(3, p.dy, 21, p.dy);
        dot(p.dx, p.dy, 2.4);
      }
    case SurgeIcons.sort:
      line(3, 5.5, 21, 5.5);
      line(3, 12, 16, 12);
      line(3, 18.5, 11, 18.5);
    case SurgeIcons.sortAlphabetically:
      path(const [3, 18, 7, 6, 11, 18]);
      line(4.5, 14, 9.5, 14);
      path(const [14, 6, 21, 6, 14, 18, 21, 18]);
    case SurgeIcons.undo:
    case SurgeIcons.redo:
      if (icon == SurgeIcons.redo) {
        c.save();
        c.translate(24, 0);
        c.scale(-1, 1);
      }
      path(const [9, 4, 3, 10, 9, 16]);
      c.drawPath(
        Path()
          ..moveTo(3, 10)
          ..lineTo(13, 10)
          ..quadraticBezierTo(21, 10, 21, 19),
        pen,
      );
      if (icon == SurgeIcons.redo) c.restore();
    case SurgeIcons.dragHandle:
      line(4, 9, 20, 9);
      line(4, 15, 20, 15);
    case SurgeIcons.reorderGrip:
      for (final y in const [5.5, 12.0, 18.5]) {
        dot(9, y, 1.45);
        dot(15, y, 1.45);
      }
    case SurgeIcons.play:
      path(const [6, 3.5, 20, 12, 6, 20.5, 6, 3.5]);
    case SurgeIcons.pause:
      circle(12, 12, 9);
      line(9.5, 9, 9.5, 15);
      line(14.5, 9, 14.5, 15);
    case SurgeIcons.stop:
      box(5, 5, 19, 19, 2.6);
    case SurgeIcons.visibility:
    case SurgeIcons.visibilityFilled:
    case SurgeIcons.visibilityOff:
      c.drawPath(
        Path()
          ..moveTo(1.8, 12)
          ..cubicTo(7, 2.7, 17, 2.7, 22.2, 12)
          ..cubicTo(17, 21.3, 7, 21.3, 1.8, 12),
        pen,
      );
      circle(12, 12, 3.1);
      if (icon == SurgeIcons.visibilityOff) line(3, 3, 21, 21);
    case SurgeIcons.info:
      circle(12, 12, 9);
      dot(12, 8);
      line(12, 11.5, 12, 16.5);
    case SurgeIcons.error:
    case SurgeIcons.errorOutline:
      circle(12, 12, 9);
      bang();
    case SurgeIcons.warning:
      path(const [12, 3, 22, 20, 2, 20, 12, 3]);
      line(12, 10, 12, 13.5);
      dot(12, 16.7, 1.05);
    case SurgeIcons.success:
    case SurgeIcons.successOutline:
      circle(12, 12, 9);
      tick();
    case SurgeIcons.verified:
    case SurgeIcons.newRelease:
      final seal = Path();
      for (var i = 0; i < 16; i++) {
        final a = math.pi * i / 8;
        final r = i.isEven ? 10 : 8.3;
        final x = 12 + math.cos(a) * r;
        final y = 12 + math.sin(a) * r;
        if (i == 0) {
          seal.moveTo(x, y);
        } else {
          seal.lineTo(x, y);
        }
      }
      c.drawPath(seal..close(), pen);
      if (icon == SurgeIcons.verified) {
        tick();
      } else {
        bang();
      }
    case SurgeIcons.photoLibrary:
      box(6, 3, 21, 18);
      path(const [2.5, 7, 2.5, 21.5, 17, 21.5]);
      dot(11, 7.3);
      path(const [6, 15, 10, 11, 13, 14, 17, 10, 21, 14]);
    case SurgeIcons.textFields:
      line(3, 5, 14, 5);
      line(8.5, 5, 8.5, 19);
      line(13, 11, 21, 11);
      line(17, 11, 17, 19);
    case SurgeIcons.dataObject:
      c.drawPath(
        Path()
          ..moveTo(8, 3)
          ..quadraticBezierTo(5, 3, 5, 6)
          ..lineTo(5, 10)
          ..lineTo(2, 12)
          ..lineTo(5, 14)
          ..lineTo(5, 18)
          ..quadraticBezierTo(5, 21, 8, 21)
          ..moveTo(16, 3)
          ..quadraticBezierTo(19, 3, 19, 6)
          ..lineTo(19, 10)
          ..lineTo(22, 12)
          ..lineTo(19, 14)
          ..lineTo(19, 18)
          ..quadraticBezierTo(19, 21, 16, 21),
        pen,
      );
    case SurgeIcons.findReplace:
      arc(10, 10, 6.8, -.03, 1.77);
      path(const [10, 5.2, 15.5, 5.2, 15.5, 1.8]);
      line(15, 15, 21, 21);
    case SurgeIcons.libraryOutline:
      box(6, 3, 21, 18);
      path(const [2.5, 7, 2.5, 21.5, 17, 21.5]);
      line(10, 8, 17, 8);
      line(10, 12, 15, 12);
    default:
      return false;
  }
  return true;
}
