import 'package:fl_clash/views/config/advanced_renewal.dart';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'custom/widgets.dart';

String overwriteCopy(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

class OverwriteSectionTabs<T> extends StatelessWidget {
  const OverwriteSectionTabs({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<(T value, String label)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surge.fill,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (itemValue, label) in items)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: value == itemValue,
                      child: SurgePressable(
                        onTap: () => onChanged(itemValue),
                        scaleFeedback: false,
                        borderRadius: BorderRadius.circular(12),
                        child: AnimatedContainer(
                          duration: SurgeMotion.state,
                          alignment: Alignment.center,
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: value == itemValue
                                ? surge.card
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: value == itemValue
                                ? type.controlLabel.copyWith(
                                    color: surge.textPrimary,
                                  )
                                : type.compactRowTitle.copyWith(
                                    color: surge.textSecondary,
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
}

/// First row of a lazy, grouped list. It remains a complete card when empty.
class OverwriteLibraryHeader extends StatelessWidget {
  const OverwriteLibraryHeader({
    super.key,
    required this.label,
    required this.icon,
    required this.count,
    required this.actions,
    this.subtitle,
  });
  final String label;
  final String? subtitle;
  final IconData icon;
  final int count;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SlIcon(icon, size: 21, color: surge.selectionInk(surge.card)),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: context.typography.toolTileTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final controls = Wrap(
      alignment: WrapAlignment.end,
      spacing: 4,
      children: actions,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: AdvancedListRow(
        index: 0,
        count: count + 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: LayoutBuilder(
            builder: (context, box) {
              if (actions.length > 2 ||
                  (actions.length > 1 &&
                      (box.maxWidth < 295 ||
                          MediaQuery.textScalerOf(context).scale(16) > 18))) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [title, controls],
                );
              }
              return Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 6),
                  controls,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class OverwriteLink extends StatelessWidget {
  const OverwriteLink({
    super.key,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.value,
  });
  final String label;
  final String? subtitle;
  final String? value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return ListItem(
      title: Text(label),
      subtitle: subtitle == null ? null : Text(subtitle!),
      padding: const EdgeInsets.only(left: 16, right: 12),
      minTileHeight: subtitle == null ? 52 : 62,
      minVerticalPadding: 10,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null) ...[
            Text(
              value!,
              style: context.typography.itemLabel.copyWith(
                color: surge.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
          ],
          const SlIcon(SurgeIcons.chevronRight, size: 18),
        ],
      ),
      onTap: onTap,
    );
  }
}

Widget overwriteEmpty(String label, {IconData icon = SurgeIcons.rule}) =>
    NullStatus(emptyIcon: icon, label: label);

class OverwriteSelector extends StatelessWidget {
  const OverwriteSelector({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.label,
  });
  final bool selected;
  final VoidCallback onSelect;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    checked: selected,
    label: label,
    child: SurgePressable(
      compact: true,
      onTap: onSelect,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: SurgeSelectIndicator(
            selected: selected,
            size: 21,
            iconSize: 14,
          ),
        ),
      ),
    ),
  );
}

class OverwriteRow extends StatelessWidget {
  const OverwriteRow({
    super.key,
    required this.name,
    required this.index,
    required this.count,
    required this.kind,
    required this.onTap,
    required this.trailing,
    this.target,
    this.warning,
    this.icon,
    this.muted = false,
    this.selected = false,
  });
  final int index, count;
  final String name, kind;
  final String? target, warning;
  final Widget? icon;
  final Widget trailing;
  final VoidCallback onTap;
  final bool muted, selected;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final primary = muted ? surge.textSecondary : surge.textPrimary;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: type.itemLabel.copyWith(color: primary)),
        if (kind.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            kind,
            style: type.proxyCardSubtitle.copyWith(color: surge.textSecondary),
          ),
        ],
      ],
    );
    final destination = Text(
      target ?? '',
      textAlign: TextAlign.end,
      style: type.itemLabel.copyWith(
        color: warning != null ? surge.red : primary,
      ),
    );
    return AdvancedListRow(
      index: index,
      count: count,
      selected: selected,
      indent: icon == null ? 16 : 52,
      child: SurgePressable(
        scaleFeedback: false,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.only(
            left: 16,
            right: trailing is ExcludeSemantics ? 14 : 2,
          ),
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(
            children: [
              if (icon != null) ...[icon!, const SizedBox(width: 10)],
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (target == null) return label;
                      final measure = TextPainter(
                        text: TextSpan(text: target, style: destination.style),
                        maxLines: 1,
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                      )..layout();
                      final needsLine =
                          measure.width > (constraints.maxWidth - 10) * .38;
                      measure.dispose();
                      if (needsLine ||
                          constraints.maxWidth <
                              MediaQuery.textScalerOf(context).scale(14) * 16) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label,
                            const SizedBox(height: 4),
                            Text(target!, style: destination.style),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(flex: 62, child: label),
                          const SizedBox(width: 10),
                          Expanded(flex: 38, child: destination),
                        ],
                      );
                    },
                  ),
                ),
              ),
              if (warning != null) InfoMessageButton(message: warning!),
              const SizedBox(width: 6),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class OverwriteRuleRow extends StatelessWidget {
  const OverwriteRuleRow({
    super.key,
    required this.rule,
    required this.index,
    required this.count,
    required this.onTap,
    required this.trailing,
    this.selected = false,
    this.muted = false,
    this.checkInvalid,
  });
  final int index, count;
  final Rule rule;
  final VoidCallback onTap;
  final Widget trailing;
  final bool selected, muted;
  final bool Function(Rule)? checkInvalid;

  @override
  Widget build(BuildContext context) {
    final strings = context.appLocalizations;
    final builtin =
        rule.ruleAction != RuleAction.SUB_RULE &&
        {
          ...RuleTarget.routingTargets,
          if (checkInvalid == null) 'MATCH',
        }.contains(rule.ruleTarget?.toUpperCase());
    final invalid = rule.ruleAction != RuleAction.RAW && !builtin && !muted && (checkInvalid?.call(rule) ?? false);
    final content = rule.realContent ?? '';
    return OverwriteRow(
      index: index,
      count: count,
      name: rule.ruleAction == RuleAction.MATCH
          ? overwriteCopy(context, '匹配所有请求，无条件', 'All requests')
          : content.isEmpty
          ? rule.ruleAction.value
          : content,
      kind: [
        if (content.isNotEmpty || rule.ruleAction == RuleAction.MATCH)
          rule.ruleAction == RuleAction.RAW ? rule.ruleAction.getDesc(context) : rule.ruleAction.value,
        if (rule.src) 'src',
        if (rule.noResolve) 'no-resolve',
        if (muted) overwriteCopy(context, '已停用', 'Disabled'),
      ].join(' · '),
      target: rule.realTarget,
      muted: muted,
      selected: selected,
      warning: invalid
          ? rule.targetErrorTip(
              strings.invalidSubRule(rule.subRule ?? ''),
              strings.invalidPolicy(rule.ruleTarget ?? ''),
            )
          : null,
      trailing: trailing,
      onTap: onTap,
    );
  }
}
