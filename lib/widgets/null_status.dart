import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

class EmptyStatusAction extends StatelessWidget {
  const EmptyStatusAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: surge.textPrimary,
        backgroundColor: surge.card.withValues(alpha: .8),
        side: BorderSide(color: surge.separator, width: surge.spacing.hairline),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        minimumSize: const Size(88, 38),
        textStyle: context.typography.previewLabel,
        iconAlignment: icon == SurgeIcons.forward ? IconAlignment.end : null,
      ),
      onPressed: onPressed,
      icon: SlIcon(icon, size: 18),
      label: Text(label, textAlign: TextAlign.center),
    );
  }
}

class ProxyStatusSymbol extends StatelessWidget {
  const ProxyStatusSymbol({super.key, required this.size, this.failed = false});

  final double size;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CustomPaint(
      size: Size.square(size),
      painter: _ProxyStatusPainter(
        surge.textPrimary.withValues(alpha: .78),
        failed
            ? surge.red
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xff70b8ea)
            : const Color(0xff367cb7),
        failed,
      ),
    );
  }
}

class _ProxyStatusPainter extends CustomPainter {
  const _ProxyStatusPainter(this.ink, this.accent, this.failed);
  final Color ink;
  final Color accent;
  final bool failed;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeJoin = StrokeJoin.round;
    if (failed) {
      final outline = Path()
        ..moveTo(10.55, 4.5)
        ..quadraticBezierTo(12, 2, 13.45, 4.5)
        ..lineTo(21.6, 18.3)
        ..quadraticBezierTo(23, 20.8, 20.1, 20.8)
        ..lineTo(3.9, 20.8)
        ..quadraticBezierTo(1, 20.8, 2.4, 18.3)
        ..close();
      canvas.drawPath(outline, stroke);
      stroke
        ..color = accent
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.65;
      canvas.drawLine(const Offset(12, 9), const Offset(12, 13.6), stroke);
      canvas.drawCircle(
        const Offset(12, 16.9),
        .92,
        stroke..style = PaintingStyle.fill,
      );
      return;
    }
    // The butt caps end at each ring's outer edge.
    final fork = Path()
      ..moveTo(12, 8.5)
      ..lineTo(12, 11.8)
      ..moveTo(5.25, 15.5)
      ..lineTo(5.25, 13.8)
      ..quadraticBezierTo(5.25, 11.8, 7.25, 11.8)
      ..lineTo(16.75, 11.8)
      ..quadraticBezierTo(18.75, 11.8, 18.75, 13.8)
      ..lineTo(18.75, 15.5);
    canvas.drawPath(fork, stroke);
    canvas.drawCircle(const Offset(5.25, 18.75), 2.6, stroke);
    canvas.drawCircle(const Offset(18.75, 18.75), 2.6, stroke);
    canvas.drawCircle(const Offset(12, 5.25), 2.6, stroke..color = accent);
  }

  @override
  bool shouldRepaint(_ProxyStatusPainter old) =>
      old.ink != ink || old.accent != accent || old.failed != failed;
}

class NullStatus extends StatelessWidget {
  final String label;
  final IconData? emptyIcon;

  final bool compact;
  final bool shrinkWrap;
  final String? description;
  final Widget? action;
  final Widget? symbol;

  const NullStatus({
    this.compact = false,
    this.shrinkWrap = false,
    this.description,
    this.action,
    this.symbol,
    super.key,
    required this.label,
    this.emptyIcon,
  });

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final hasDetail = description?.isNotEmpty == true;
    return Align(
      heightFactor: shrinkWrap ? 1 : null,
      alignment: Alignment(0, compact ? -.35 : -.22),
      child: SingleChildScrollView(
        primary: false,
        padding: EdgeInsets.symmetric(
          horizontal: 24,
          vertical: compact ? 16 : 24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child:
                    symbol ??
                    (emptyIcon == SurgeIcons.proxyGroup
                        ? ProxyStatusSymbol(size: compact ? 32 : 48)
                        : SlIcon(
                            emptyIcon ?? SurgeIcons.storage,
                            size: compact ? 32 : 48,

                            color: surge.textPrimary.withValues(alpha: .76),
                          )),
              ),
              SizedBox(height: compact ? 10 : 16),
              Text(
                label,
                textAlign: TextAlign.center,
                style: hasDetail || action != null
                    ? context.typography.cardTitle.copyWith(
                        color: surge.textPrimary,
                      )
                    : context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
              ),
              if (hasDetail) ...[
                const SizedBox(height: 6),
                Text(
                  description!,
                  textAlign: TextAlign.center,
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 14), action!],
            ],
          ),
        ),
      ),
    );
  }
}
