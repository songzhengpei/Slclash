import 'package:fl_clash/widgets/surge/soft_os_metrics.dart';
import 'package:fl_clash/widgets/surge/surge_motion.dart';
import 'package:fl_clash/widgets/surge/surge_pressable.dart';
import 'package:fl_clash/widgets/surge/surge_theme_extension.dart';
import 'package:flutter/material.dart';

enum SurgeMetricState { idle, loading, value, error }

/// Shared compact metric shell used by delay and future status metrics.
class SurgeMetricBadge extends StatelessWidget {
  const SurgeMetricBadge({
    super.key,
    required this.state,
    required this.label,
    required this.background,
    required this.border,
    required this.foreground,
    this.onTap,
    this.width = 64,
    this.singleLayer = false,
  });

  final SurgeMetricState state;
  final String label;
  final Color background;
  final Color border;
  final Color foreground;
  final VoidCallback? onTap;
  final double width;
  final bool singleLayer;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final metrics = SoftOsMetrics.of(context);
    final height = metrics.value(surge.controls.statusPillHeight);
    return SurgePressable(
      compact: true,
      borderRadius: BorderRadius.circular(height / 2),
      onTap: onTap,
      child: SizedBox(
        width: metrics.value(width),
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(height / 2),
            border: Border.all(color: border, width: surge.spacing.hairline),
          ),
          child: singleLayer
              ? Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _content(context),
                  ),
                )
              : AnimatedSwitcher(
                  duration: SurgeMotion.state,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.center,
                    children: [...previousChildren, ?currentChild],
                  ),
                  child: Center(key: ValueKey(label), child: _content(context)),
                ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) => state == SurgeMetricState.loading
      ? SizedBox.square(
          dimension: 12,
          child: CircularProgressIndicator(strokeWidth: 1.6, color: foreground),
        )
      : Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: context.typography.badgeLabel.copyWith(color: foreground),
        );
}
