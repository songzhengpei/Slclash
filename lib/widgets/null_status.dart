import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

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
      icon: SlIcon(icon, renewal: true, size: 18),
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
  final Widget illustration;
  final IconData? emptyIcon;

  final bool compact;
  final bool renewed;
  final String? description;
  final Widget? action;
  final Widget? symbol;

  const NullStatus({
    this.compact = false,
    this.renewed = useR54,
    this.description,
    this.action,
    this.symbol,
    super.key,
    required this.label,
    this.emptyIcon,
    this.illustration = const DataEmptyIllustration(),
  });

  @override
  Widget build(BuildContext context) {
    if (renewed) {
      final surge = SurgeTheme.of(context);
      final hasDetail = description?.isNotEmpty == true;
      return Align(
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
                              renewal: true,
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
    return Align(
      alignment: const Alignment(0.0, -0.25),
      child: Wrap(
        direction: Axis.vertical,
        runAlignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (useR49 && emptyIcon != null)
            _EmptySymbol(emptyIcon!)
          else
            illustration,
          const SizedBox(height: 16),
          Text(
            label,
            textAlign: TextAlign.center,
            style: context.typography.supporting.copyWith(
              color: SurgeTheme.of(context).textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class LogEmptyIllustration extends StatelessWidget {
  const LogEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/log.svg');
}

class ProxyEmptyIllustration extends StatelessWidget {
  const ProxyEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/proxy.svg');
}

class DataEmptyIllustration extends StatelessWidget {
  const DataEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/data.svg');
}

class ProfileEmptyIllustration extends StatelessWidget {
  const ProfileEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/profile.svg');
}

class ScriptEmptyIllustration extends StatelessWidget {
  const ScriptEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/script.svg');
}

class RuleEmptyIllustration extends StatelessWidget {
  const RuleEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/rule.svg');
}

class ConnectionEmptyIllustration extends StatelessWidget {
  const ConnectionEmptyIllustration({super.key});

  @override
  Widget build(BuildContext context) =>
      const _SoftOsEmptyIllustration('assets/images/empty/connection.svg');
}

class _EmptySymbol extends StatelessWidget {
  const _EmptySymbol(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SlIcon(
      icon,
      size: 48,
      color: SurgeTheme.of(context).textPrimary.withValues(alpha: .76),
    ),
  );
}

class _SoftOsEmptyIllustration extends StatelessWidget {
  const _SoftOsEmptyIllustration(this.assetPath);

  final String assetPath;

  @override
  Widget build(BuildContext context) {
    if (useR49) {
      return _EmptySymbol(switch (assetPath) {
        'assets/images/empty/log.svg' => SurgeIcons.logs,
        'assets/images/empty/proxy.svg' => SurgeIcons.network,
        'assets/images/empty/profile.svg' => SurgeIcons.profiles,
        'assets/images/empty/script.svg' => SurgeIcons.code,
        'assets/images/empty/rule.svg' => SurgeIcons.rule,
        'assets/images/empty/connection.svg' => SurgeIcons.connections,
        _ => SurgeIcons.library,
      });
    }
    final surge = SurgeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 184,
      height: 184,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surge.card.withValues(alpha: isDark ? 0.58 : 0.72),
        borderRadius: BorderRadius.circular(46),
        border: Border.all(
          color: surge.separator.withValues(alpha: isDark ? 0.72 : 0.58),
          width: surge.spacing.hairline,
        ),
      ),
      child: _ThemeAwareSvg(assetPath),
    );
  }
}

class _ThemeAwareSvg extends StatelessWidget {
  const _ThemeAwareSvg(this.assetPath);

  final String assetPath;

  String _colorToHex(Color color) {
    return color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return FutureBuilder<String>(
      future: rootBundle.loadString(assetPath),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          var svg = snapshot.data!;
          svg = svg.replaceAll(
            '#E8DEF8',
            '#${_colorToHex(surge.separator.withValues(alpha: 0.82))}',
          );
          svg = svg.replaceAll(
            '#6750A4',
            '#${_colorToHex(surge.textSecondary.withValues(alpha: 0.72))}',
          );
          svg = svg.replaceAll('#FDF7FF', '#${_colorToHex(surge.card)}');
          svg = svg.replaceAll('#C4C7C5', '#${_colorToHex(surge.separator)}');
          return SvgPicture.string(svg, width: 160, height: 160);
        }
        if (snapshot.hasError) {
          return SlIcon(SurgeIcons.error, color: surge.textSecondary);
        }
        return const SizedBox.square(dimension: 160);
      },
    );
  }
}
