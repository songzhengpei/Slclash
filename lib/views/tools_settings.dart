import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'tools_icons.dart';

class ToolsGroup extends StatelessWidget {
  const ToolsGroup({super.key, required this.title, required this.entries, this.top = 16});
  final String title;
  final List<ToolEntry> entries;
  final double top;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Text(title, style: context.typography.sectionTitle.copyWith(color: surge.textSecondary)),
          ),
          SurgeListSurface(
            child: Column(
              children: [
                for (final (index, entry) in entries.indexed) ...[
                  if (index != 0)
                    Divider(height: 0, thickness: surge.spacing.hairline, indent: 48, color: surge.separator),
                  entry,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ToolEntry extends StatelessWidget {
  const ToolEntry(this.glyph, this.title, this.hint, this.onTap, {super.key});

  final ToolGlyph glyph;
  final String title;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 51),
          padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
          child: Row(
            children: [
              CustomPaint(
                size: const Size.square(20),
                painter: ToolIconPainter(glyph, surge.textPrimary.withValues(alpha: .85)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 3,
                  children: [
                    Text(title, style: context.typography.rowTitle.copyWith(color: surge.textPrimary)),
                    if (hint != null)
                      Text(hint!, style: context.typography.supporting.copyWith(color: surge.textSecondary)),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              SlIcon(
                glyph == ToolGlyph.language ? SurgeIcons.expand : SurgeIcons.chevronRight,
                size: 18,
                color: surge.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
