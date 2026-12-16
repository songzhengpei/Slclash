import 'package:fl_clash/views/tool_detail.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const useR46 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R46');

class AdvancedEmpty extends StatelessWidget {
  const AdvancedEmpty({super.key, required this.symbol, required this.label});
  final ToolSymbol symbol;
  final String label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -.23),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.scale(scale: 2.4, child: ToolSymbolIcon(symbol)),
          const SizedBox(height: 28),
          Text(
            label,
            textAlign: TextAlign.center,
            style: context.typography.rowTitle.copyWith(
              color: SurgeTheme.of(context).textSecondary,
            ),
          ),
        ],
      ),
    ),
  );
}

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
