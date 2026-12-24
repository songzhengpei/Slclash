import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';

import 'surge_motion.dart';
import 'surge_pressable.dart';
import 'surge_theme_extension.dart';

@immutable
class SurgeSegmentedItem<T> {
  const SurgeSegmentedItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

class SurgeSegmentedControl<T> extends StatelessWidget {
  const SurgeSegmentedControl({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.height,
    this.padding = const EdgeInsets.all(3),
  });

  final T value;
  final List<SurgeSegmentedItem<T>> items;
  final ValueChanged<T> onChanged;
  final double? height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.circular(surge.radii.button);
    final height = this.height ?? surge.controls.segmentedHeight;

    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: surge.fill,
        borderRadius: radius,
        border: Border.all(color: surge.separator, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in items)
            Expanded(
              child: _SurgeSegment<T>(
                item: item,
                selected: item.value == value,
                onChanged: onChanged,
              ),
            ),
        ],
      ),
    );
  }
}

class _SurgeSegment<T> extends StatelessWidget {
  const _SurgeSegment({
    required this.item,
    required this.selected,
    required this.onChanged,
  });

  final SurgeSegmentedItem<T> item;
  final bool selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final foreground = selected ? surge.primary : surge.textSecondary;

    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : SurgeMotion.reveal,
      curve: SurgeMotion.stateCurve,
      decoration: BoxDecoration(
        // Keep RGB fixed. Interpolating toward transparent black darkens
        // both thumbs midway through a light-theme selection change.
        color: surge.card.withValues(alpha: selected ? .92 : 0),
        borderRadius: BorderRadius.circular(surge.radii.button),
        border: Border.all(
          color: surge.separator.withValues(alpha: selected ? .72 : 0),
          width: surge.spacing.hairline,
        ),
      ),
      child: SurgePressable(
        onTap: () => onChanged(item.value),
        scaleFeedback: false,
        overlayFeedback: false,
        borderRadius: BorderRadius.circular(surge.radii.button),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.icon != null) ...[
                SlIcon(item.icon, duotone: false, color: foreground, size: 15),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: context.typography.controlLabel.copyWith(
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
