import 'package:fl_clash/widgets/null_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

enum ProxiesEmptyStateKind { loading, timeout, coreUnavailable, failed, empty }

class ProxiesEmptyState extends StatelessWidget {
  const ProxiesEmptyState({
    super.key,
    required this.label,
    this.description,
    this.actionLabel,
    this.onAction,
    this.actionLoading = false,
    this.kind = ProxiesEmptyStateKind.empty,
  });

  final String label;
  final String? description;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool actionLoading;
  final ProxiesEmptyStateKind kind;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);

    final state = actionLoading ? ProxiesEmptyStateKind.loading : kind;
    return NullStatus(
      label: label,
      description: description,
      symbol: switch (state) {
        ProxiesEmptyStateKind.loading => SizedBox.square(
          dimension: 32,
          child: CircularProgressIndicator(
            color: surge.primary,
            backgroundColor: surge.textPrimary.withValues(alpha: .12),
            strokeWidth: 2.5,
          ),
        ),
        ProxiesEmptyStateKind.empty => const ProxyStatusSymbol(size: 52),
        ProxiesEmptyStateKind.failed => const ProxyStatusSymbol(
          size: 52,
          failed: true,
        ),
        ProxiesEmptyStateKind.timeout => SlIcon(
          SurgeIcons.schedule,
          size: 52,
          color: surge.orange,
        ),
        ProxiesEmptyStateKind.coreUnavailable => SlIcon(
          SurgeIcons.wifiDisabled,
          size: 52,
          color: surge.red,
        ),
      },
      action:
          state == ProxiesEmptyStateKind.loading ||
              actionLabel == null ||
              onAction == null
          ? null
          : EmptyStatusAction(
              onPressed: onAction!,
              icon: kind == ProxiesEmptyStateKind.coreUnavailable
                  ? SurgeIcons.cloudSync
                  : SurgeIcons.refresh,
              label: actionLabel!,
            ),
    );
  }
}
