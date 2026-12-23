import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const bool useR44 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R44');

class ToolDetailList extends StatelessWidget {
  const ToolDetailList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.fromLTRB(
      16,
      8,
      16,
      32 + MediaQuery.paddingOf(context).bottom,
    ),
    children: [
      for (final (index, child) in children.indexed) ...[
        if (index > 0) const SizedBox(height: 16),
        child,
      ],
    ],
  );
}

class ToolDetailGroup extends StatelessWidget {
  const ToolDetailGroup({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 7),
            child: Text(
              title!,
              style: context.typography.sectionTitle.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
        SurgeListSurface(
          child: Column(
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  Divider(
                    indent: 48,
                    height: 0,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                child,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class ToolDetailRow extends StatelessWidget {
  const ToolDetailRow(
    this.symbol,
    this.title, {
    super.key,
    this.detail,
    this.subtitle,
    this.onTap,
    this.toggle,
    this.danger = false,
  });
  final ToolSymbol symbol;
  final String title;
  final String? detail;
  final String? subtitle;
  final VoidCallback? onTap;
  final SwitchDelegate? toggle;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final style = context.typography;
    final ink = danger ? surge.red : surge.textPrimary;
    final control = toggle;
    final secondary = style.supporting.copyWith(color: surge.textSecondary);
    final text = Text(title, style: style.toolTileTitle.copyWith(color: ink));
    final value = detail;
    return Semantics(
      toggled: control?.value,
      child: SurgePressable(
        scaleFeedback: false,
        onTap: control == null
            ? onTap
            : () => control.onChanged?.call(!control.value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
          child: Row(
            children: [
              ToolSymbolIcon(symbol, danger: danger),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (value == null)
                      text
                    else
                      OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        spacing: 10,
                        overflowSpacing: 3,
                        children: [
                          text,
                          Text(value, style: secondary),
                        ],
                      ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!, style: secondary),
                    ],
                  ],
                ),
              ),
              if (control != null) ...[
                const SizedBox(width: 10),
                ExcludeSemantics(
                  child: IgnorePointer(
                    child: SurgeSwitch(
                      glass: true,
                      value: control.value,
                      onChanged: control.onChanged,
                    ),
                  ),
                ),
              ] else if (onTap != null && !danger) ...[
                const SizedBox(width: 5),
                SlIcon(
                  SurgeIcons.chevronRight,
                  size: 18,
                  color: surge.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum ToolSymbol {
  cloud,
  upload,
  download,
  file,
  strategy,
  reset,
  update,
  changes,
  code,
  project,
  core,
  terminal,
  message,
  log,
  warning,
  clear,
  appearance,
  launcher,
  color,
  text,
}

class ToolSymbolIcon extends StatelessWidget {
  const ToolSymbolIcon(this.symbol, {super.key, this.danger = false});
  final ToolSymbol symbol;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final accent = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff5ed9bd)
        : const Color(0xff198d79);
    return CustomPaint(
      size: const Size.square(20),
      painter: _SymbolPainter(
        symbol,
        danger ? surge.red : surge.textPrimary.withValues(alpha: .85),
        danger ? surge.red : accent,
      ),
    );
  }
}

class _SymbolPainter extends CustomPainter {
  const _SymbolPainter(this.symbol, this.ink, this.accent);
  final ToolSymbol symbol;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.55
      ..color = ink;
    void draw(Path path, [bool highlight = false]) =>
        canvas.drawPath(path, pen..color = highlight ? accent : ink);
    void box(
      double left,
      double top,
      double right,
      double bottom, [
      double radius = 2,
    ]) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(left, top, right, bottom),
        Radius.circular(radius),
      ),
      pen,
    );
    switch (symbol) {
      case ToolSymbol.cloud:
        draw(
          Path()
            ..moveTo(6, 15.5)
            ..lineTo(5.5, 15.5)
            ..cubicTo(.7, 15.5, .2, 8.8, 4.9, 8)
            ..cubicTo(6, 1.3, 14.5, 2.5, 15, 8)
            ..cubicTo(19.7, 8.5, 19.5, 15.5, 14.3, 15.5)
            ..lineTo(14, 15.5),
        );
        draw(
          Path()
            ..moveTo(10, 17)
            ..lineTo(10, 9)
            ..moveTo(7, 12)
            ..lineTo(10, 9)
            ..lineTo(13, 12),
          true,
        );
      case ToolSymbol.upload:
      case ToolSymbol.download:
        draw(
          Path()
            ..moveTo(2.5, 12)
            ..lineTo(2.5, 15)
            ..quadraticBezierTo(2.5, 17, 5, 17)
            ..lineTo(15, 17)
            ..quadraticBezierTo(17.5, 17, 17.5, 15)
            ..lineTo(17.5, 12),
        );
        final up = symbol == ToolSymbol.upload;
        draw(
          Path()
            ..moveTo(10, 2.5)
            ..lineTo(10, 12.5)
            ..moveTo(6, 7.5)
            ..lineTo(10, up ? 3.5 : 11.5)
            ..lineTo(14, 7.5),
          up,
        );
      case ToolSymbol.file:
      case ToolSymbol.changes:
        draw(
          Path()
            ..moveTo(11, 2)
            ..lineTo(5.5, 2)
            ..quadraticBezierTo(3.5, 2, 3.5, 4)
            ..lineTo(3.5, 16)
            ..quadraticBezierTo(3.5, 18, 5.5, 18)
            ..lineTo(14.5, 18)
            ..quadraticBezierTo(16.5, 18, 16.5, 16)
            ..lineTo(16.5, 7.5)
            ..close()
            ..moveTo(11, 2)
            ..lineTo(11, 7.5)
            ..lineTo(16.5, 7.5),
        );
        draw(
          Path()
            ..moveTo(7, 11)
            ..lineTo(13, 11)
            ..moveTo(7, 14)
            ..lineTo(11, 14),
        );
      case ToolSymbol.strategy:
        draw(
          Path()
            ..moveTo(2, 10)
            ..lineTo(6, 10)
            ..cubicTo(10, 10, 9, 5, 13, 5)
            ..lineTo(17, 5)
            ..moveTo(14, 2)
            ..lineTo(17, 5)
            ..lineTo(14, 8)
            ..moveTo(6, 10)
            ..cubicTo(10, 10, 9, 15, 13, 15)
            ..lineTo(17, 15)
            ..moveTo(14, 12)
            ..lineTo(17, 15)
            ..lineTo(14, 18),
        );
      case ToolSymbol.reset:
      case ToolSymbol.update:
        draw(
          Path()
            ..addArc(const Rect.fromLTWH(2.6, 2.6, 14.8, 14.8), -2.4, 5.35)
            ..moveTo(4.5, 1.6)
            ..lineTo(4.5, 5.7)
            ..lineTo(8.5, 5.7),
        );
        if (symbol == ToolSymbol.update) {
          draw(
            Path()
              ..moveTo(10, 14)
              ..lineTo(10, 8)
              ..moveTo(7.6, 10.4)
              ..lineTo(10, 8)
              ..lineTo(12.4, 10.4),
            true,
          );
        }
      case ToolSymbol.code:
        draw(
          Path()
            ..moveTo(6, 5.5)
            ..lineTo(1.75, 10)
            ..lineTo(6, 14.5)
            ..moveTo(14, 5.5)
            ..lineTo(18.25, 10)
            ..lineTo(14, 14.5)
            ..moveTo(11.5, 3)
            ..lineTo(8.5, 17),
        );
      case ToolSymbol.project:
        for (final point in const [
          Offset(5, 4),
          Offset(15, 5),
          Offset(5, 16),
        ]) {
          canvas.drawCircle(point, 2.15, pen);
        }
        draw(
          Path()
            ..moveTo(5, 6.2)
            ..lineTo(5, 13.8)
            ..moveTo(5, 13)
            ..cubicTo(6, 9, 15, 13, 15, 7.2),
        );
      case ToolSymbol.core:
        box(4, 4, 16, 16, 2.5);
        box(7.5, 7.5, 12.5, 12.5, 1);
        for (final x in [7.5, 12.5]) {
          draw(
            Path()
              ..moveTo(x, 2)
              ..lineTo(x, 4)
              ..moveTo(x, 16)
              ..lineTo(x, 18)
              ..moveTo(2, x)
              ..lineTo(4, x)
              ..moveTo(16, x)
              ..lineTo(18, x),
          );
        }
      case ToolSymbol.terminal:
        box(2, 3.5, 18, 16.5, 3);
        draw(
          Path()
            ..moveTo(5.8, 7.5)
            ..lineTo(8.5, 10)
            ..lineTo(5.8, 12.5),
        );
        draw(
          Path()
            ..moveTo(11, 12.5)
            ..lineTo(14.5, 12.5),
          true,
        );
      case ToolSymbol.message:
        draw(
          Path()
            ..moveTo(2, 6)
            ..quadraticBezierTo(2, 3, 5, 3)
            ..lineTo(15, 3)
            ..quadraticBezierTo(18, 3, 18, 6)
            ..lineTo(18, 12)
            ..quadraticBezierTo(18, 15, 15, 15)
            ..lineTo(10, 15)
            ..lineTo(5, 18)
            ..lineTo(5, 15)
            ..quadraticBezierTo(2, 15, 2, 12)
            ..close()
            ..moveTo(6, 8)
            ..lineTo(14, 8)
            ..moveTo(6, 11)
            ..lineTo(11, 11),
        );
      case ToolSymbol.log:
        for (final y in [5.0, 10.0, 15.0]) {
          draw(
            Path()
              ..moveTo(2.5, y)
              ..lineTo(4, y)
              ..moveTo(7.5, y)
              ..lineTo(17.5, y),
          );
        }
      case ToolSymbol.warning:
        draw(
          Path()
            ..moveTo(8.5, 3.5)
            ..quadraticBezierTo(10, 1, 11.5, 3.5)
            ..lineTo(18, 14.5)
            ..quadraticBezierTo(19.5, 17, 16.5, 17)
            ..lineTo(3.5, 17)
            ..quadraticBezierTo(.5, 17, 2, 14.5)
            ..close()
            ..moveTo(10, 7.5)
            ..lineTo(10, 11)
            ..moveTo(10, 14)
            ..lineTo(10, 14.1),
        );
      case ToolSymbol.clear:
        draw(
          Path()
            ..moveTo(2, 5)
            ..lineTo(18, 5)
            ..moveTo(7, 2.5)
            ..lineTo(13, 2.5)
            ..moveTo(4, 5)
            ..lineTo(5, 17.5)
            ..lineTo(15, 17.5)
            ..lineTo(16, 5)
            ..moveTo(8, 9)
            ..lineTo(8, 14)
            ..moveTo(12, 9)
            ..lineTo(12, 14),
        );
      case ToolSymbol.appearance:
        draw(
          Path()
            ..moveTo(11, 2.5)
            ..cubicTo(6, 2, 2.4, 5.6, 2.4, 10)
            ..cubicTo(2.4, 18.7, 14.6, 20.8, 17.5, 12.2)
            ..cubicTo(11.4, 13.6, 7.4, 7.3, 11, 2.5)
            ..close(),
        );
        draw(
          Path()
            ..moveTo(15.5, 2.6)
            ..lineTo(15.5, 7.4)
            ..moveTo(13.1, 5)
            ..lineTo(17.9, 5),
          true,
        );
      case ToolSymbol.launcher:
        box(2.5, 2.5, 17.5, 17.5, 4.5);
        canvas.drawCircle(const Offset(10, 10), 3.25, pen..color = accent);
      case ToolSymbol.color:
        canvas.drawCircle(const Offset(10, 10), 7.6, pen);
        draw(
          Path()
            ..addArc(const Rect.fromLTWH(5.8, 5.8, 8.4, 8.4), -1.57, 3.14)
            ..close(),
          true,
        );
      case ToolSymbol.text:
        draw(
          Path()
            ..moveTo(1.5, 16)
            ..lineTo(6.8, 3.5)
            ..lineTo(12, 16)
            ..moveTo(3.6, 11.3)
            ..lineTo(10, 11.3),
        );
        draw(
          Path()
            ..moveTo(12.2, 8)
            ..lineTo(18.4, 8)
            ..moveTo(15.3, 8)
            ..lineTo(15.3, 16),
          true,
        );
    }
  }

  @override
  bool shouldRepaint(_SymbolPainter oldDelegate) =>
      oldDelegate.symbol != symbol ||
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent;
}
