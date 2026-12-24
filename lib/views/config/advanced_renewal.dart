import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

class AdvancedListRow extends StatelessWidget {
  const AdvancedListRow({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.selected = false,
    this.indent = 16,
  });
  final int index;
  final int count;
  final bool selected;
  final double indent;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = Radius.circular(surge.radii.card);
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: index == 0 ? radius : Radius.zero,
        bottom: index == count - 1 ? radius : Radius.zero,
      ),
      child: ColoredBox(
        color: selected
            ? Color.alphaBlend(
                surge.primary.withValues(alpha: .055),
                surge.card,
              )
            : surge.card,
        child: Column(
          children: [
            child,
            if (index != count - 1)
              Divider(
                indent: indent,
                height: 0,
                thickness: surge.spacing.hairline,
                color: surge.separator.withValues(alpha: .66),
              ),
          ],
        ),
      ),
    );
  }
}
