import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:flutter/material.dart';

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
