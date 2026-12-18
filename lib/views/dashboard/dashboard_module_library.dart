part of 'dashboard_modules_editor.dart';

/// Real-Scale 06 Frosted Bento Component Library sheet.
///
/// Renders available modules at their true `2×1` (`148 dp`) / paired `1×1`
/// (`130 dp`) / `compactWide` (`>= 92 dp`) Bento proportions so users preview
/// exact physical shape and density before tapping to add or swap.
class _ModuleLibrary extends StatelessWidget {
  const _ModuleLibrary({
    required this.current,
    required this.replaced,
    required this.builder,
    required this.layout,
  });

  final List<DashboardModule> current;
  final DashboardModule? replaced;
  final DashboardBlockBuilder builder;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final metrics = DashboardBentoMetrics(layout);
    final radius = BorderRadius.circular(metrics.radius);
    final cardDecoration = DashboardSurface.cardDecoration(
      surge: surge,
      brightness: brightness,
      borderRadius: radius,
    );

    final filtered = DashboardModule.values
        .where((m) => replaced == null ? !current.contains(m) : m != replaced)
        .toList();
    // Group 2×1 full-width modules before 1×1 half-width modules so 1×1 tiles
    // pair cleanly side-by-side at their true physical proportions.
    final options = [
      ...filtered.where((m) => m.span == BentoSpan.full),
      ...filtered.where((m) => m.span == BentoSpan.half),
    ];
    final title = replaced == null
        ? (zh ? '添加组件' : 'Add widget')
        : (zh ? '替换${replaced!.label(zh)}' : 'Replace ${replaced!.label(zh)}');

    Widget buildTile(DashboardModule module, {required bool compactWide}) {
      final swap = current.contains(module);
      final label = module.label(zh);
      final action = swap
          ? (zh ? '互换' : 'Swap')
          : replaced == null
          ? (zh ? '添加' : 'Add')
          : (zh ? '替换为' : 'Replace with');
      return SurgePressable(
        key: ValueKey('pick-${module.name}'),
        borderRadius: radius,
        semanticLabel: zh ? '$action$label' : '$action $label',
        onTap: () => Navigator.of(context).pop(module),
        child: DashboardBentoTileScope(
          compactWide: compactWide,
          suppressTrailing: swap,
          child: DecoratedBox(
            decoration: cardDecoration,
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  ExcludeSemantics(
                    child: IgnorePointer(
                      child: builder(
                        layout,
                        module,
                        preview: true,
                        sample: true,
                      ),
                    ),
                  ),
                  if (swap)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: surge.elevatedCard.withValues(
                                alpha: dark ? 0.92 : 0.96,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: surge.green.withValues(alpha: 0.35),
                                width: 0.75,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: dark ? 0.28 : 0.08,
                                  ),
                                  offset: const Offset(0, 1),
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SlIcon(
                                    SurgeIcons.swap,
                                    size: 12,
                                    color: surge.green,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    action,
                                    style: context.typography.badgeLabel
                                        .copyWith(color: surge.green),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget buildPairRow(BentoRow row) {
      final pair = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: buildTile(row.modules[0], compactWide: false)),
          SizedBox(width: metrics.gap),
          Expanded(child: buildTile(row.modules[1], compactWide: false)),
        ],
      );
      if (metrics.lockFixedHeight) {
        return SizedBox(height: metrics.unit1x1Height, child: pair);
      }
      return IntrinsicHeight(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.unit1x1Height),
          child: pair,
        ),
      );
    }

    Widget buildSingleRow(BentoRow row) {
      final tile = buildTile(row.modules[0], compactWide: row.compactWide);
      return ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: row.compactWide
              ? metrics.compactWideHeight
              : metrics.unit2x1Height,
        ),
        child: tile,
      );
    }

    return AdaptiveSheetScaffold(
      materialPreview: true,
      title: title,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = layout.pageHorizontalPadding;
          final innerWidth = math.max(
            0.0,
            constraints.maxWidth - horizontalPadding * 2,
          );
          final allowTwoColumns =
              innerWidth >= DashboardBentoGrid.twoColumnMinWidth &&
              layout.textScale <= DashboardBentoGrid.twoColumnMaxTextScale;
          final rows = planBentoRows(options, allowTwoColumns: allowTwoColumns);

          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              4,
              horizontalPadding,
              24,
            ),
            itemCount: rows.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12, left: 4),
                  child: Text(
                    zh ? '以下为示例数据' : 'Previews use sample data',
                    style: context.typography.supporting.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                );
              }
              final row = rows[index - 1];
              return Padding(
                padding: EdgeInsets.only(
                  bottom: index == rows.length ? 0 : metrics.gap,
                ),
                child: row.isPair ? buildPairRow(row) : buildSingleRow(row),
              );
            },
          );
        },
      ),
    );
  }
}
