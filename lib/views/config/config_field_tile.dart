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
            child: valueWidget ?? Text(
              value!,
              style: context.typography.supporting.copyWith(color: color),
              textAlign: TextAlign.end,
            ),
          ),
          const SizedBox(width: _gap),
        ],
        SlIcon(SurgeIcons.chevronRight, size: _arrow, color: color),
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
    final showBadge = source != null && !silent.contains(source);
    final titleStyle = context.typography.rowTitle.copyWith(color: surge.textPrimary);
    final heading = Text(title, style: titleStyle);
    final detail = Wrap(
      spacing: 6,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showBadge) ConfigSourceBadge(source!),
        if (subtitle?.isNotEmpty == true)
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
    );
    const gap = 8.0;
    Widget row(Widget left) => Row(
      children: [Expanded(child: left), const SizedBox(width: gap), trailing(context)],
    );
    Widget labels(Widget top, Widget bottom) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [top, if (detail.children.isNotEmpty) bottom],
      ),
    );
    Widget content() {
      final regular = row(labels(heading, detail));
      if (this case ConfigSelectTile(value: final String summary) when detail.children.isNotEmpty) {
        return LayoutBuilder(
          builder: (context, box) {
            double width(String text, TextStyle style) => TextPainter.computeWidth(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            );
            const reserved = gap + ConfigSelectTile._arrow + ConfigSelectTile._gap;
            final available = box.maxWidth - reserved - width(title, titleStyle);
            if (available >= ConfigSelectTile._maxValueWidth ||
                available >= width(summary, context.typography.supporting)) {
              return regular;
            }
            // Give the title the entire row when the value would force it to wrap.
            return labels(FittedBox(fit: BoxFit.scaleDown, child: heading), row(detail));
          },
        );
      }
      return regular;
    }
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
            child: content(),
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
