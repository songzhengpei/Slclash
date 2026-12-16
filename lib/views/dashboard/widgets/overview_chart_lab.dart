import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum OverviewChartStyle {
  original('01 原样'),
  line('02 纯线'),
  filled('03 轻填充');

  const OverviewChartStyle(this.label);
  final String label;
}

final _style = ValueNotifier(OverviewChartStyle.filled);

class OverviewChartLab extends StatelessWidget {
  const OverviewChartLab({super.key, required this.builder});

  static ValueListenable<OverviewChartStyle> get selection => _style;

  final Widget Function(OverviewChartStyle style) builder;

  Future<void> _choose(BuildContext context) async {
    final choice = await showDialog<OverviewChartStyle>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        return SimpleDialog(
          title: Text('流量曲线', style: theme.textTheme.titleSmall),
          constraints: const BoxConstraints(maxWidth: 280),
          contentPadding: const EdgeInsets.all(12),
          children: [
            for (final style in OverviewChartStyle.values)
              ListTile(
                title: Text(style.label),
                selected: style == _style.value,
                selectedColor: colors.onPrimaryContainer,
                selectedTileColor: colors.primaryContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                trailing: style == _style.value
                    ? const SlIcon(SurgeIcons.confirm, size: 20)
                    : null,
                onTap: () => Navigator.pop(context, style),
              ),
          ],
        );
      },
    );
    if (choice != null) _style.value = choice;
  }

  @override
  Widget build(BuildContext context) {
    if (betaUiRelease) return builder(OverviewChartStyle.filled);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _choose(context),
      child: ValueListenableBuilder<OverviewChartStyle>(
        valueListenable: _style,
        builder: (_, style, _) => builder(style),
      ),
    );
  }
}
