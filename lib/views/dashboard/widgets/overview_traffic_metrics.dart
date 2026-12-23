import 'dart:math' as math;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'overview_traffic_ring.dart';

/// Fixed outer insets and first/last anchors shared by half-width tiles.
/// An unbounded row (large type) grows with its content instead of clipping.
class DashboardTileGrid extends StatelessWidget {
  const DashboardTileGrid({super.key, required this.rows});
  final List<Widget> rows;

  static EdgeInsets padding(DashboardResponsiveLayout layout) =>
      EdgeInsets.symmetric(
        horizontal: layout.geometry(14),
        vertical: layout.geometry(12),
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      for (final (index, row) in rows.indexed)
        if (index == 0 || index == rows.length - 1)
          ConstrainedBox(
            // Match the connection count's 24 sp × 1.25 line box. Even a
            // single flag or a short city name keeps the same optical centre.
            constraints: BoxConstraints(minHeight: index == 0 ? 30 : 18),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: row,
            ),
          )
        else
          row,
    ],
  );
}

Text overviewMetricText({
  required String number,
  required String unit,
  required TextStyle style,
  required TextStyle unitStyle,
  double gap = 1.5,
}) => Text.rich(
  TextSpan(
    text: number,
    children: [
      WidgetSpan(child: SizedBox(width: gap)),
      TextSpan(text: unit, style: unitStyle),
    ],
  ),
  semanticsLabel: '$number$unit',
  style: style.copyWith(fontFeatures: SlclashTypeScale.tabularFigures),
  maxLines: 1,
  softWrap: false,
);

class OverviewTrafficMetrics extends StatelessWidget {
  const OverviewTrafficMetrics({
    super.key,
    required this.traffic,
    required this.layout,
    required this.connected,
    required this.rate,
    this.separate = false,
  });

  final Traffic traffic;
  final DashboardResponsiveLayout layout;
  final bool connected;
  final bool rate;
  final bool separate;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final upload = surge.semantic.palette.latencySlow;
    final download = surge.semantic.palette.latencyGood;
    // Both rows share the space to the right of the title and ring column.
    final reserved = layout.requiresReflow
        ? 0.0
        : math.max(
            layout.geometry(112),
            layout.textIcon(18) + layout.geometry(20) + 64 * layout.textScale,
          );
    final width = (layout.cardInnerWidth - reserved - 2)
        .clamp(0.0, layout.geometry(192))
        .toDouble();
    Widget amount(IconData icon, num bytes, Color active) => Expanded(
      child: _reading(
        context,
        layout: layout,
        icon: icon,
        bytes: bytes,
        color: connected ? active : surge.textSecondary,
        rate: rate,
      ),
    );

    final stacked = separate && !rate;
    final line = math.max(layout.legacy(28), 20 * layout.textScale);
    return SizedBox(
      width: separate ? double.infinity : width,
      height: separate
          ? (stacked ? 2 * line + layout.geometry(8) : line)
          : math.max(layout.legacy(28), layout.textIcon(18)),
      child: Flex(
        direction: stacked ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: stacked
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          amount(SurgeIcons.arrowUp, traffic.up, upload),
          SizedBox(width: layout.geometry(8), height: layout.geometry(8)),
          amount(SurgeIcons.arrowDown, traffic.down, download),
        ],
      ),
    );
  }
}

Widget _reading(
  BuildContext context, {
  required DashboardResponsiveLayout layout,
  required IconData icon,
  required num bytes,
  required Color color,
  required bool rate,
  bool inRing = false,
}) {
  final formatted = bytes.traffic;
  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: inRing ? Alignment.center : Alignment.centerRight,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      children: [
        SlIcon(
          icon,
          duotone: false,
          color: color,
          size: layout.textIcon(inRing ? 12 : 14),
        ),
        SizedBox(width: layout.geometry(inRing ? 1.5 : 3)),
        overviewMetricText(
          number: formatted.value,
          unit: rate ? '${formatted.unit}/s' : formatted.unit,
          unitStyle: inRing
              ? SlclashTypeScale.overviewRingUnit
              : SlclashTypeScale.overviewTrafficUnit,
          style: context.typography
              .overviewTraffic(inRing: inRing)
              .copyWith(color: color),
        ),
      ],
    ),
  );
}

class OverviewRingReadout extends StatelessWidget {
  const OverviewRingReadout({
    super.key,
    required this.traffic,
    required this.layout,
  });

  final Traffic traffic;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final color = SurgeTheme.of(context).textSecondary;
    Widget line(IconData icon, num bytes) => Expanded(
      child: _reading(
        context,
        layout: layout,
        icon: icon,
        bytes: bytes,
        color: color,
        rate: false,
        inRing: true,
      ),
    );
    return LayoutBuilder(
      builder: (_, constraints) {
        // Keep the diagonal of both lines inside the ring's opening.
        final diameter = math.min(
          layout.legacy(84),
          constraints.biggest.shortestSide,
        );
        final opening = math.max(
          0.0,
          diameter - 2 * OverviewTrafficRing.strokeWidth,
        );
        return Center(
          child: SizedBox(
            width: opening * .78,
            height: opening * .52,
            child: Column(
              children: [
                line(SurgeIcons.arrowUp, traffic.up),
                line(SurgeIcons.arrowDown, traffic.down),
              ],
            ),
          ),
        );
      },
    );
  }
}
