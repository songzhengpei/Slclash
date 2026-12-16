import 'dart:math' as math;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class ToolsShortcuts extends StatelessWidget {
  const ToolsShortcuts({super.key, required this.items});

  final List<NavigationItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final surge = SurgeTheme.of(context);
    final style = context.typography.itemLabel.copyWith(
      color: surge.textPrimary,
    );
    final labels = [for (final item in items) Intl.message(item.label.name)];
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double minWidth = 56;
    for (final text in labels) {
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      minWidth = math.max(minWidth, painter.width.ceilToDouble() + 14);
    }
    painter.dispose();

    return SurgeCard(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: EdgeInsets.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.45, -1.2),
            radius: 1.55,
            colors: [
              Colors.white.withValues(
                alpha: Theme.of(context).brightness == Brightness.dark
                    ? 0.055
                    : 0.48,
              ),
              Colors.white.withValues(alpha: 0),
            ],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fit = (constraints.maxWidth / minWidth).floor().clamp(1, 4);
            final rows = (items.length / fit).ceil();
            final columns = (items.length / rows).ceil();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int start = 0; start < items.length; start += columns)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (
                          int i = start;
                          i < math.min(start + columns, items.length);
                          i++
                        ) ...[
                          if (i > start)
                            Center(
                              child: Container(
                                width: 0.5,
                                height: 30,
                                color: surge.separator,
                              ),
                            ),
                          Expanded(
                            child: _Shortcut(
                              item: items[i],
                              label: labels[i],
                              style: style,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.item,
    required this.label,
    required this.style,
  });

  final NavigationItem item;
  final String label;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final description = item.description == null
        ? null
        : Intl.message(item.description!);
    final accent = ToolsShortcutGlyph.accentOf(context, item.label);
    final button = Semantics(
      hint: description,
      child: SurgePressable(
        scaleFeedback: false,
        onTap: () => showExtend(context, builder: item.builder),
        child: Container(
          constraints: const BoxConstraints(minHeight: 88),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: accent == null
                    ? item.icon
                    : CustomPaint(
                        size: const Size.square(24),
                        painter: ToolsShortcutGlyph(
                          item.label,
                          SurgeTheme.of(
                            context,
                          ).textPrimary.withValues(alpha: 0.88),
                          accent,
                        ),
                      ),
              ),
              const SizedBox(height: 7),
              Text(label, style: style, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
    if (description == null || description.isEmpty) return button;
    return Tooltip(
      message: description,
      excludeFromSemantics: true,
      child: button,
    );
  }
}

class ToolsShortcutGlyph extends CustomPainter {
  const ToolsShortcutGlyph(this.label, this.ink, this.accent);

  static Color? accentOf(BuildContext context, PageLabel label) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (label) {
      PageLabel.requests =>
        dark ? const Color(0xff5ed9bd) : const Color(0xff198d79),
      PageLabel.connections =>
        dark ? const Color(0xff7cbaff) : const Color(0xff387ed2),
      PageLabel.resources =>
        dark ? const Color(0xffb59afa) : const Color(0xff8660ce),
      PageLabel.logs =>
        dark ? const Color(0xffffc36a) : const Color(0xffc57b16),
      _ => null,
    };
  }

  final PageLabel label;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink;
    switch (label) {
      case PageLabel.requests:
        canvas.drawPath(
          Path()
            ..moveTo(7.5, 19)
            ..lineTo(7.5, 3.75)
            ..moveTo(3.5, 7.75)
            ..lineTo(7.5, 3.75)
            ..lineTo(11.5, 7.75),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(16.5, 5)
            ..lineTo(16.5, 20.25)
            ..moveTo(12.5, 16.25)
            ..lineTo(16.5, 20.25)
            ..lineTo(20.5, 16.25),
          pen..color = accent,
        );
      case PageLabel.connections:
        canvas.drawPath(
          Path()
            ..moveTo(12, 8)
            ..lineTo(12, 11.5)
            ..moveTo(5.5, 15.5)
            ..lineTo(5.5, 14)
            ..quadraticBezierTo(5.5, 11.5, 8, 11.5)
            ..lineTo(16, 11.5)
            ..quadraticBezierTo(18.5, 11.5, 18.5, 14)
            ..lineTo(18.5, 15.5),
          pen,
        );
        for (final x in [5.5, 18.5]) {
          canvas.drawCircle(Offset(x, 18), 2.55, pen);
        }
        canvas.drawCircle(const Offset(12, 5.5), 2.6, pen..color = accent);
      case PageLabel.resources:
        for (final y in [12.25, 16.5]) {
          canvas.drawPath(
            Path()
              ..moveTo(3, y)
              ..lineTo(12, y + 4.5)
              ..lineTo(21, y),
            pen,
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(3, 8)
            ..lineTo(12, 3.5)
            ..lineTo(21, 8)
            ..lineTo(12, 12.5)
            ..close(),
          pen..color = accent,
        );
      case PageLabel.logs:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(2.5, 4, 21.5, 20),
            const Radius.circular(4),
          ),
          pen,
        );
        canvas.drawPath(
          Path()
            ..moveTo(7, 9)
            ..lineTo(10.25, 12)
            ..lineTo(7, 15),
          pen,
        );
        canvas.drawLine(
          const Offset(13, 15),
          const Offset(17, 15),
          pen..color = accent,
        );
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(ToolsShortcutGlyph oldDelegate) =>
      oldDelegate.label != label ||
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent;
}
