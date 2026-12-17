part of 'dashboard_modules_editor.dart';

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
    final options = DashboardModule.values
        .where((m) => replaced == null ? !current.contains(m) : m != replaced)
        .toList();
    final title = replaced == null
        ? (zh ? '添加组件' : 'Add widget')
        : (zh ? '替换${replaced!.label(zh)}' : 'Replace ${replaced!.label(zh)}');
    return AdaptiveSheetScaffold(
      materialPreview: true,
      title: title,
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: options.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10, left: 6),
              child: Text(
                zh ? '以下为示例数据' : 'Previews use sample data',
                style: context.typography.supporting.copyWith(
                  color: surge.textSecondary,
                ),
              ),
            );
          }
          final module = options[index - 1];
          final swap = current.contains(module);
          final label = module.label(zh);
          final action = swap
              ? (zh ? '互换' : 'Swap')
              : replaced == null
              ? (zh ? '添加' : 'Add')
              : (zh ? '替换为' : 'Replace with');
          final radius = BorderRadius.circular(20);
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SurgePressable(
              key: ValueKey('pick-${module.name}'),
              borderRadius: radius,
              semanticLabel: zh ? '$action$label' : '$action $label',
              onTap: () => Navigator.of(context).pop(module),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: surge.card,
                  borderRadius: radius,
                ),
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        builder(layout, module, preview: true, sample: true),
                        if (swap)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              layout.cardHorizontalPadding,
                              0,
                              layout.cardHorizontalPadding,
                              12,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                SlIcon(
                                  SurgeIcons.swap,
                                  size: 17,
                                  color: surge.green,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  action,
                                  style: context.typography.controlLabel
                                      .copyWith(color: surge.green),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
