import 'dart:math' as math;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:flutter/material.dart';

import 'surge_motion.dart';
import 'surge_pressable.dart';
import 'surge_theme_extension.dart';

part 'surge_sliding_track.dart';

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

  // The dashboard fixes the geometry of both its rows together. Elsewhere
  // allow longer labels and icons to wrap without shrinking any of the text.
  Widget _slidingTrack(BuildContext context, BoxConstraints bounds) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(context.typography.rowTitle);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final width = (bounds.maxWidth - padding.horizontal) / items.length - 8;
    var labelHeight = 0.0;
    var stackIcons = false;
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: style),
        textScaler: scaler,
        textDirection: direction,
      )..layout(maxWidth: math.max(1, width));
      // Keep every label on the same baseline when one icon needs to move.
      if (item.icon != null && painter.maxIntrinsicWidth + 23 > width) {
        stackIcons = true;
      }
      labelHeight = math.max(labelHeight, painter.height);
      painter.dispose();
    }
    final track = math.max(38.0, labelHeight + (stackIcons ? 21 : 0) + 12);
    return SurgeSlidingTrack<T>(
      value: value,
      items: items,
      onChanged: onChanged,
      hitHeight: math.max(track, math.max(44, height ?? 0)),
      trackHeight: track,
      outerRadius: 13,
      thumbRadius: 10,
      padding: padding,
      wrap: true,
      stackIcons: stackIcons,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (items.length == 3) return LayoutBuilder(builder: _slidingTrack);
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
