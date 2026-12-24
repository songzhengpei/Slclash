part of 'dashboard_modules_editor.dart';

class _AddModuleButton extends StatelessWidget {
  const _AddModuleButton({
    super.key,
    required this.count,
    required this.zh,
    required this.enabled,
    required this.onTap,
  });
  final int count;
  final bool zh, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final total = DashboardModule.values.length;
    final full = count == total;
    final label = full
        ? (zh ? '已添加全部组件' : 'All widgets added')
        : (zh ? '添加组件' : 'Add widget');
    final radius = BorderRadius.circular(18);
    return SurgePressable(
      enabled: enabled,
      onTap: enabled ? onTap : null,
      borderRadius: radius,
      child: DecoratedBox(
        decoration: DashboardSurface.cardDecoration(
          surge: surge,
          brightness: Theme.of(context).brightness,
          borderRadius: radius,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              spacing: 5,
              children: [
                if (!full)
                  SlIcon(SurgeIcons.add, size: 18, color: surge.textPrimary),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: context.typography.controlLabel.copyWith(
                        color: full ? surge.textSecondary : surge.textPrimary,
                      ),
                    ),
                  ),
                ),
                Text(
                  '$count / $total',
                  style: context.typography.detailLabel.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LayoutActionCard extends StatelessWidget {
  const _LayoutActionCard({
    super.key,
    required this.undo,
    required this.removed,
    required this.zh,
    required this.enabled,
    required this.onTap,
  });
  final bool undo, zh, enabled;
  final DashboardModule? removed;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.circular(18);
    final label = undo
        ? (zh ? '撤销' : 'Undo')
        : (zh ? '恢复默认布局' : 'Restore default layout');
    final ink = undo
        ? surge.semantic.palette.check
        : enabled
        ? surge.textPrimary
        : surge.textSecondary;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: SurgePressable(
        enabled: enabled,
        semanticLabel: undo && removed != null
            ? (zh
                  ? '已移除${removed!.label(zh)}，撤销'
                  : 'Removed ${removed!.label(zh)}, undo')
            : label,
        onTap: enabled ? onTap : null,
        borderRadius: radius,
        child: TweenAnimationBuilder<double>(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          tween: Tween(begin: undo ? 0 : 1, end: 1),
          builder: (context, t, child) => Opacity(opacity: t, child: child),
          child: DecoratedBox(
            decoration: DashboardSurface.cardDecoration(
              surge: surge,
              brightness: Theme.of(context).brightness,
              borderRadius: radius,
            ),
            child: SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        SlIcon(
                          undo ? SurgeIcons.undo : SurgeIcons.dashboardOutlined,
                          size: 18,
                          color: ink,
                        ),
                        Text(
                          undo
                              ? label
                              : zh
                              ? '恢复默认'
                              : 'Reset',
                          style: context.typography.controlLabel.copyWith(
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
