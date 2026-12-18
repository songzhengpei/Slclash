import 'dart:math' as math;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/num.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'overview_traffic_ring.dart';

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
  style: style,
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final semantic = surge.semantic;
    final target = dark ? Colors.white : Colors.black;
    final upload = Color.lerp(
      semantic.dashboardDynamicActive,
      target,
      dark ? 0.37 : 0.12,
    )!;
    final download = Color.lerp(
      semantic.dashboardActiveGreen,
      target,
      dark ? 0.16 : 0.33,
    )!;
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
        crossAxisAlignment: stacked ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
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
        SlIcon(icon, duotone: false, color: color, size: layout.textIcon(inRing ? 12 : 14)),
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
