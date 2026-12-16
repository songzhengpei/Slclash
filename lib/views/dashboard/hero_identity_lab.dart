import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/widgets/surge/dashboard_control_finish.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const bool heroIdentityEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_HERO_IDENTITY');

enum HeroIdentity { original, route, orbit, fork }

// Keep the selection across dashboard remounts, but only for this process.
final _identity = ValueNotifier(
  heroIdentityEnabled ? HeroIdentity.fork : HeroIdentity.original,
);

class HeroIdentityLab extends StatelessWidget {
  const HeroIdentityLab({super.key, required this.builder});

  final Widget Function(BuildContext context, HeroIdentity identity) builder;

  Future<void> _choose(BuildContext context) async {
    final choice = await showDialog<HeroIdentity>(
      context: context,
      builder: (_) => HeroIdentityDialog(
        selected: _identity.value,
        finish: dashboardFinishEnabled ? dashboardControlFinish : null,
      ),
    );
    if (choice != null) _identity.value = choice;
  }

  @override
  Widget build(BuildContext context) {
    if (!heroIdentityEnabled && !dashboardFinishEnabled) {
      return builder(context, HeroIdentity.original);
    }
    if (betaUiRelease) return builder(context, _identity.value);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _choose(context),
      child: ValueListenableBuilder<HeroIdentity>(
        valueListenable: _identity,
        builder: (context, identity, _) => builder(context, identity),
      ),
    );
  }
}

class HeroIdentityDialog extends StatelessWidget {
  const HeroIdentityDialog({super.key, required this.selected, this.finish});

  final HeroIdentity selected;
  final ValueNotifier<DashboardControlFinish>? finish;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.all(24),
      constraints: const BoxConstraints(maxWidth: 280),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(theme, '连接样式'),
            for (final identity in HeroIdentity.values)
              _identityOption(context, identity),
            if (finish case final notifier?) ...[
              const Divider(indent: 14, endIndent: 14),
              _heading(theme, '首页控件材质'),
              for (final value in DashboardControlFinish.values)
                _option(
                  context,
                  label: switch (value) {
                    DashboardControlFinish.original => '01 原样',
                    DashboardControlFinish.satin => '02 柔光',
                    DashboardControlFinish.glass => '03 磨砂玻璃',
                  },
                  active: notifier.value == value,
                  onTap: () {
                    notifier.value = value;
                    Navigator.pop(context);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heading(ThemeData theme, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );

  Widget _identityOption(BuildContext context, HeroIdentity identity) {
    final (label, icon) = switch (identity) {
      HeroIdentity.original => ('原版', SurgeIcons.dashboardOutlined),
      HeroIdentity.route => ('折线路径', SurgeIcons.route),
      HeroIdentity.orbit => ('环形轨迹', SurgeIcons.selector),
      HeroIdentity.fork => ('分流', SurgeIcons.outboundMode),
    };
    return _option(
      context,
      label: label,
      icon: icon,
      active: selected == identity,
      onTap: () => Navigator.pop(context, identity),
    );
  }

  Widget _option(
    BuildContext context, {
    required String label,
    IconData? icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    final foreground = active ? colors.onPrimaryContainer : colors.onSurface;
    const corners = BorderRadius.all(Radius.circular(16));
    return Semantics(
      selected: active,
      button: true,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: corners,
          color: active ? colors.primaryContainer : null,
        ),
        child: InkWell(
          borderRadius: corners,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                if (icon != null) ...[
                  SlIcon(icon, size: 20, color: foreground),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(
                      context,
                    ).textTheme.titleSmall?.copyWith(color: foreground),
                  ),
                ),
                if (active)
                  SlIcon(SurgeIcons.confirm, size: 20, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
