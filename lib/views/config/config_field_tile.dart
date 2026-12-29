import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/list.dart' show SurgeSwitch;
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
    super.readOnly,
    super.onReadOnlyTap,
    super.source,
    super.subtitle,
    super.onReset,
    super.resetLabel,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  VoidCallback get onTap =>
      () => onChanged(!value);

  @override
  Widget trailing(BuildContext context) =>
      SurgeSwitch(value: value, onChanged: readOnly ? null : onChanged);
}

class ConfigSelectTile extends _ConfigTile {
  const ConfigSelectTile({
    super.key,
    required super.title,
    required this.onTap,
    this.value,
    this.valueWidget,
    this.onView,
    super.subtitleLines,
    super.preview,
    super.readOnly,
    super.onReadOnlyTap,
    super.source,
    super.subtitle,
    super.onReset,
    super.resetLabel,
  });

  @override
  final VoidCallback onTap;
  final String? value;
  final Widget? valueWidget;
  @override
  final VoidCallback? onView;
  static const _maxValueWidth = 110.0;
  static const _gap = 5.0;
  static const _arrow = 18.0;

  @override
  Widget trailing(BuildContext context) {
    final color = SurgeTheme.of(context).textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (valueWidget != null || value != null) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxValueWidth),
            child:
                valueWidget ??
                Text(
                  value!,
                  style: context.typography.supporting.copyWith(color: color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
          ),
          const SizedBox(width: _gap),
        ],
        if (!readOnly || onView != null || onReadOnlyTap != null)
          SlIcon(SurgeIcons.chevronRight, size: _arrow, color: color),
      ],
    );
  }
}

abstract class _ConfigTile extends StatelessWidget {
  const _ConfigTile({
    super.key,
    required this.title,
    this.readOnly = false,
    this.onReadOnlyTap,
    this.source,
    this.subtitle,
    this.subtitleLines,
    this.preview,
    this.onReset,
    this.resetLabel,
  });

  final String title;
  final FieldSource? source;
  final bool readOnly;
  final VoidCallback? onReadOnlyTap;
  VoidCallback? get onView => null;
  final String? subtitle;
  final int? subtitleLines;
  final String? preview;
  final VoidCallback? onReset;
  final String? resetLabel;
  VoidCallback get onTap;
  Widget trailing(BuildContext context);

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final select = this is ConfigSelectTile;
    const silent = {FieldSource.profile, FieldSource.coreDefault};
    final effectiveResetLabel =
        resetLabel ??
        (source == FieldSource.globalOverride ? '清除覆写' : '恢复订阅默认');
    final showBadge = source != null && !silent.contains(source);
    final titleStyle = context.typography.rowTitle.copyWith(
      color: surge.textPrimary,
    );
    final heading = FittedBox(
      alignment: AlignmentDirectional.centerStart,
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Text(title, maxLines: 1, style: titleStyle),
          if (showBadge) ConfigSourceBadge(source!),
        ],
      ),
    );
    final tap = readOnly ? (onView ?? onReadOnlyTap) : onTap;
    final reset = readOnly ? null : onReset;
    final tile = InkWell(
      onTap: tap,
      onLongPress: reset,
      child: Opacity(
        opacity: readOnly ? .62 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 51),
          padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
          child: Row(
            spacing: 4,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    heading,
                    if (subtitle?.isNotEmpty == true)
                      Text(
                        subtitle!,
                        maxLines: subtitleLines ?? 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (reset != null)
                IconButton(
                  tooltip: effectiveResetLabel,
                  onPressed: reset,
                  icon: SlIcon(
                    SurgeIcons.replay,
                    size: 16,
                    color: surge.textSecondary,
                    duotone: false,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              IgnorePointer(ignoring: readOnly, child: trailing(context)),
            ],
          ),
        ),
      ),
    );
    if (reset != null) {
      return Semantics(
        enabled: tap != null,
        readOnly: readOnly,
        button: select ? true : null,
        child: tile,
      );
    }
    return MergeSemantics(
      child: Semantics(
        enabled: tap != null,
        readOnly: readOnly,
        button: select ? true : null,
        child: tile,
      ),
    );
  }
}
