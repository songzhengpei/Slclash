import 'package:fl_clash/common/icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const bool heroIdentityEnabled =
    kProfileMode && bool.fromEnvironment('SL_HERO_IDENTITY');

enum HeroIdentity { original, route, orbit }

// Keep the selection across dashboard remounts, but only for this process.
final _identity = ValueNotifier(HeroIdentity.orbit);

class HeroIdentityLab extends StatelessWidget {
  const HeroIdentityLab({super.key, required this.builder});

  final Widget Function(BuildContext context, HeroIdentity identity) builder;

  Future<void> _choose(BuildContext context) async {
    final choice = await showDialog<HeroIdentity>(
      context: context,
      builder: (_) => HeroIdentityDialog(selected: _identity.value),
    );
    if (choice != null) _identity.value = choice;
  }

  @override
  Widget build(BuildContext context) {
    if (!heroIdentityEnabled) return builder(context, HeroIdentity.original);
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
  const HeroIdentityDialog({super.key, required this.selected});

  final HeroIdentity selected;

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
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Semantics(
                header: true,
                child: Text(
                  '连接样式',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            for (final identity in HeroIdentity.values)
              _option(context, identity),
          ],
        ),
      ),
    );
  }

  Widget _option(BuildContext context, HeroIdentity identity) {
    final (label, icon) = switch (identity) {
      HeroIdentity.original => ('原版', SurgeIcons.dashboardOutlined),
      HeroIdentity.route => ('折线路径', SurgeIcons.route),
      HeroIdentity.orbit => ('环形轨迹', SurgeIcons.selector),
    };
    final active = selected == identity;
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
          onTap: () => Navigator.pop(context, identity),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Icon(icon, size: 20, color: foreground),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(
                      context,
                    ).textTheme.titleSmall?.copyWith(color: foreground),
                  ),
                ),
                if (active)
                  Icon(SurgeIcons.confirm, size: 20, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
