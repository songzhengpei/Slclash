part of 'dashboard_modules_editor.dart';

/// Preview the same 1×1, 2×1 and 2×2 templates as the live grid.
class _ModuleLibrary extends StatefulWidget {
  const _ModuleLibrary({
    required this.current,
    required this.onAdd,
    required this.replaced,
    required this.halfOnly,
    required this.builder,
    required this.layout,
  });

  final List<DashboardModule> current;
  final ValueChanged<DashboardModule>? onAdd;
  final DashboardModule? replaced;
  final bool halfOnly;
  final DashboardBlockBuilder builder;
  final DashboardResponsiveLayout layout;

  @override
  State<_ModuleLibrary> createState() => _ModuleLibraryState();
}

class _ModuleLibraryState extends State<_ModuleLibrary> {
  final selected = <DashboardModule>{};
  @override
  Widget build(BuildContext context) {
    final _ModuleLibrary(
      :layout,
      :builder,
      :current,
      :replaced,
      :halfOnly,
      :onAdd,
    ) = widget;

    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final metrics = DashboardBentoMetrics(layout);
    final radius = BorderRadius.circular(metrics.radius);
    final cardDecoration = DashboardSurface.cardDecoration(
      surge: surge,
      brightness: brightness,
      borderRadius: radius,
    );

    final options = [
      for (final span in [
        if (replaced != null) replaced.span,
        ...BentoSpan.values.where((size) => size != replaced?.span),
      ])
        if (!halfOnly || span == BentoSpan.half)
          for (final m in DashboardModule.values)
            if (!selected.contains(m) &&
                m.span == span &&
                (replaced == null ? !current.contains(m) : m != replaced))
              m,
    ];
    final title = halfOnly
        ? (zh ? '添加 1×1 组件' : 'Add 1×1 widget')
        : replaced == null
        ? (zh ? '添加组件' : 'Add widget')
        : (zh ? '替换${replaced.label(zh)}' : 'Replace ${replaced.label(zh)}');

    Widget buildTile(DashboardModule module) {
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
        onTap: () {
          if (onAdd == null) {
            Navigator.of(context).pop(module);
            return;
          }
          if (!selected.add(module)) return;
          onAdd(module);
          if (options.length == 1) {
            Navigator.of(context).pop();
          } else {
            setState(() {});
          }
        },
        child: DashboardBentoTileScope(
          suppressTrailing: swap,
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              DecoratedBox(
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
                                  color: surge.elevatedCard,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    action,
                                    style: context.typography.badgeLabel
                                        .copyWith(
                                          color: surge.semantic.palette.check,
                                        ),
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
              if (replaced == null)
                const Positioned(
                  right: 0,
                  top: 0,
                  child: DashboardEditBadge(SurgeIcons.add),
                ),
            ],
          ),
        ),
      );
    }

    final rows = planBentoRows(options);
    String sizeLabel(BentoSpan span) => switch (span) {
      BentoSpan.half => '1×1',
      BentoSpan.full => '2×1',
      BentoSpan.tall => '2×2',
    };
    final horizontalPadding = layout.pageHorizontalPadding;
    return AdaptiveSheetScaffold(
      materialPreview: true,
      title: title,
      body: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          4,
          horizontalPadding,
          24,
        ),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          final startsGroup = index == 0 || rows[index - 1].span != row.span;
          return Padding(
            padding: EdgeInsets.only(
              bottom: index == rows.length - 1 ? 0 : metrics.rowGap,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (startsGroup)
                  Padding(
                    padding: EdgeInsets.fromLTRB(3, index == 0 ? 0 : 5, 3, 9),
                    child: Row(
                      children: [
                        Text(
                          sizeLabel(row.span),
                          style: context.typography.sectionTitle.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                        if (index == 0)
                          Expanded(
                            child: Text(
                              zh ? '以下为示例数据' : 'Previews use sample data',
                              textAlign: TextAlign.end,
                              style: context.typography.detailLabel.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                metrics.buildRow(row, buildTile),
              ],
            ),
          );
        },
      ),
    );
  }
}
