import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

class RuntimeTaskRow extends StatelessWidget {
  const RuntimeTaskRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SurgeTheme.of(context);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 51),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              children: [
                SlIcon(
                  icon,
                  size: 20,
                  color: colors.textPrimary,
                  duotone: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final titleText = Text(
                        title,
                        style: context.typography.rowTitle.copyWith(
                          color: colors.textPrimary,
                        ),
                      );
                      final valueText = Text(
                        value,
                        textAlign: TextAlign.end,
                        style: context.typography.supporting.copyWith(
                          color: colors.textSecondary,
                        ),
                      );
                      if (value.isEmpty) return titleText;
                      if (constraints.maxWidth <
                          MediaQuery.textScalerOf(context).scale(210)) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [titleText, valueText],
                        );
                      }
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (Localizations.localeOf(context).languageCode ==
                              'zh')
                            titleText
                          else
                            Flexible(child: titleText),
                          const SizedBox(width: 8),
                          Flexible(child: valueText),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 6),
                SlIcon(
                  SurgeIcons.chevronRight,
                  size: 17,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
