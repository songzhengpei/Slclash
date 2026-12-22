import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

class ConfigSourceBadge extends StatelessWidget {
  const ConfigSourceBadge(this.source, {super.key});

  final FieldSource source;

  @override
  Widget build(BuildContext context) {
    final label = switch (source) {
      FieldSource.profile || FieldSource.coreDefault => null,
      FieldSource.appDefault => '自动补全',
      FieldSource.globalOverride => '共用设置',
      FieldSource.profileOverride => '已修改',
    };
    if (label == null) return const SizedBox.shrink();
    final surge = SurgeTheme.of(context);
    final automatic = source == FieldSource.appDefault;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: automatic ? surge.fill : surge.primary.withValues(alpha: .10),
      ),
      child: Text(
        label,
        style: context.typography.badgeLabel.copyWith(
          color: automatic ? surge.textSecondary : surge.primary,
        ),
      ),
    );
  }
}

class ConfigSwitchTile extends _ConfigTile {
  const ConfigSwitchTile({
    super.key,
    required super.title,
    required this.value,
    required this.onChanged,
    super.source,
    super.subtitle,
    super.onReset,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  VoidCallback get onTap =>
      () => onChanged(!value);

  @override
  Widget trailing(BuildContext context) => Switch(
    value: value,
    onChanged: onChanged,
    inactiveThumbColor: SurgeTheme.of(context).textSecondary,
  );
}

class ConfigSelectTile extends _ConfigTile {
  const ConfigSelectTile({
    super.key,
    required super.title,
    required this.onTap,
    this.value,
    this.valueWidget,
    super.subtitleLines,
    super.preview,
    super.source,
    super.subtitle,
    super.onReset,
  });

  @override
  final VoidCallback onTap;
  final String? value;
  final Widget? valueWidget;

  @override
  Widget trailing(BuildContext context) {
    final color = SurgeTheme.of(context).textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (valueWidget != null || value != null) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: valueWidget ?? Text(
              value!,
              style: context.typography.supporting.copyWith(color: color),
              textAlign: TextAlign.end,
            ),
          ),
          const SizedBox(width: 5),
        ],
        SlIcon(SurgeIcons.chevronRight, size: 18, color: color),
      ],
    );
  }
}

abstract class _ConfigTile extends StatelessWidget {
  const _ConfigTile({
    super.key,
    required this.title,
    this.source,
    this.subtitle,
    this.subtitleLines,
    this.preview,
    this.onReset,
  });

  final String title;
  final FieldSource? source;
  final String? subtitle;
  final int? subtitleLines;
  final String? preview;
  final VoidCallback? onReset;
  VoidCallback get onTap;
  Widget trailing(BuildContext context);

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final select = this is ConfigSelectTile;
    const silent = {FieldSource.profile, FieldSource.coreDefault};
    final resetHint = source == FieldSource.globalOverride ? '长按清除覆写' : '长按恢复原值';
    final labels = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: context.typography.rowTitle.copyWith(color: surge.textPrimary)),
            if (source != null && !silent.contains(source))
              ConfigSourceBadge(source!),
          ],
        ),
        if (subtitle?.isNotEmpty ?? false) ...[
          const SizedBox(height: 3),
          Wrap(
            spacing: 12,
            runSpacing: 3,
            children: [
              Text(
                subtitle!,
                maxLines: subtitleLines,
                overflow: subtitleLines == null ? null : TextOverflow.ellipsis,
                style: context.typography.supporting.copyWith(color: surge.textSecondary),
              ),
              if (preview?.isNotEmpty == true)
                Text(
                  preview!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.supporting.copyWith(color: surge.textPrimary),
                ),
            ],
          ),
        ],
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: select ? true : null,
        hint: onReset == null ? null : resetHint,
        child: InkWell(
          onTap: onTap,
          onLongPress: onReset,
          child: Container(
            constraints: const BoxConstraints(minHeight: 51),
            padding: const EdgeInsets.only(left: 16, right: 12),
            child: Row(
              children: [
                Expanded(
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: labels),
                ),
                const SizedBox(width: 8),
                trailing(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ConfigScopeBar extends StatelessWidget {
  const ConfigScopeBar({
    super.key,
    required this.profileName,
    required this.global,
    required this.onChanged,
  });

  final String profileName;
  final bool global;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = surge.radii.button;
    Widget segment(bool all, String label) {
      final selected = global == all;
      return Expanded(
        flex: all ? 4 : 7,
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? surge.elevatedCard : Colors.transparent,
            borderRadius: BorderRadius.circular(radius - 3),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onChanged(all),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                alignment: Alignment.center,
                child: Text(
                  label,
                  maxLines: all ? null : 1,
                  overflow: all ? null : TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: context.typography.controlLabel.copyWith(
                    color: selected ? surge.textPrimary : surge.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: surge.fill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: surge.separator, width: .5),
      ),
      child: Row(children: [segment(false, '当前订阅 · $profileName'), segment(true, '所有订阅')]),
    );
  }
}
