import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

/// Both cells share the outer frame and a single seam. An odd last cell
/// keeps its ordinary width and the empty half has no gesture recognizer.
class ProxyPairRow extends StatelessWidget {
  const ProxyPairRow({
    super.key,
    required this.first,
    this.second,
    required this.last,
  });

  final Widget first;
  final Widget? second;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final line = surge.spacing.hairline;
    final divider = surge.separator.withValues(alpha: 0.35);
    final side = BorderSide(
      color: surge.separator.withValues(alpha: 0.74),
      width: line,
    );
    final radius = BorderRadius.vertical(
      bottom: last ? Radius.circular(surge.radii.card) : Radius.zero,
    );
    final row = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border(
          left: side,
          right: side,
          bottom: last ? side : BorderSide.none,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: first),
              Expanded(child: second ?? ColoredBox(color: surge.card)),
            ],
          ),
          IgnorePointer(
            child: Center(
              child: Container(width: line, color: divider),
            ),
          ),
          if (!last)
            Positioned(
              left: 16,
              right: 16,
              bottom: 0,
              height: line,
              child: IgnorePointer(child: ColoredBox(color: divider)),
            ),
        ],
      ),
    );
    return last ? ClipRRect(borderRadius: radius, child: row) : row;
  }
}
