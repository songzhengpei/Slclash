import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'glass.dart';
import 'package:fl_clash/enum/enum.dart';

class InfoMessageButton extends StatelessWidget {
  final String message;

  const InfoMessageButton({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: message,
        onPressed: () {
          globalState.showMessage(
            message: TextSpan(text: message),
            cancelable: false,
          );
        },
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        icon: SlIcon(
          SurgeIcons.info,
          size: SurgeIconSize.regular,
          color: surge.red,
        ),
      ),
    );
  }
}

class OverwriteSectionHeader extends StatelessWidget {
  const OverwriteSectionHeader({super.key, required this.label, this.actions});

  final String label;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.supporting.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
          if (actions?.isNotEmpty == true) ...[
            const SizedBox(width: 12),
            Row(mainAxisSize: MainAxisSize.min, children: actions!),
          ],
        ],
      ),
    );
  }
}

class OverwriteCountPill extends StatelessWidget {
  const OverwriteCountPill({super.key, required this.value});

  final Object value;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 30),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: surge.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(surge.radii.button),
        border: Border.all(
          color: surge.primary.withValues(alpha: 0.14),
          width: surge.spacing.hairline,
        ),
      ),
      child: Text(
        '$value',
        maxLines: 1,
        style: context.typography.badgeLabel.copyWith(color: surge.primary),
      ),
    );
  }
}

class OverwriteIconButton extends StatelessWidget {
  const OverwriteIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final color = destructive ? surge.red : surge.primary;
    return SizedBox.square(
      dimension: 40,
      child: IconButton.filledTonal(
        onPressed: onPressed,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          backgroundColor: color.withValues(alpha: 0.11),
          foregroundColor: color,
        ),
        icon: SlIcon(icon, size: 18),
      ),
    );
  }
}

class OverwriteListItem extends StatelessWidget {
  const OverwriteListItem({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onPressed,
    this.invalid = false,
    bool? selected,
    this.destructive = false,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
  }) : _selection = selected;

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final bool invalid;
  final bool? _selection;
  bool get selected => _selection ?? false;
  final bool destructive;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    if (OverwriteGlass.active(context)) return _glassRow(context, surge);
    final activeColor = destructive || invalid ? surge.red : surge.primary;
    return Padding(
      padding: margin,
      child: SurgeActionCard(
        onTap: onPressed,
        selected: selected,
        destructive: destructive || invalid,
        variant: SurgeActionCardVariant.filled,
        borderRadius: surge.radii.list,
        padding: padding,
        child: Row(
          children: [
            if (leading != null) ...[
              IconTheme.merge(
                data: IconThemeData(color: activeColor, size: 20),
                child: leading!,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DefaultTextStyle.merge(
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.controlLabel.copyWith(
                      color: destructive || invalid
                          ? surge.red
                          : selected
                          ? surge.primary
                          : surge.textPrimary,
                    ),
                    child: title,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    DefaultTextStyle.merge(
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                      child: subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              IconTheme.merge(
                data: IconThemeData(color: surge.textSecondary, size: 18),
                child: trailing!,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _glassRow(BuildContext context, SurgeTheme surge) {
    final position = ItemPositionProvider.of(context)?.position;
    final last =
        position == ItemPosition.end || position == ItemPosition.startAndEnd;
    final color = invalid || destructive ? surge.red : surge.textPrimary;
    final control = trailing;
    final label = title is TooltipText
        ? Text((title as TooltipText).text.data ?? '')
        : title;
    final value = switch (control) {
      final Switch sw => SurgeSwitch(
        value: sw.value,
        onChanged: sw.onChanged,
        glass: true,
      ),
      SlIcon(icon: SurgeIcons.confirm) when selected => null,
      _ => control,
    };
    return Semantics(
      selected: _selection,
      child: Material(
        color: selected ? surge.selectedFill : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            margin: EdgeInsets.symmetric(
              horizontal: _selection == null ? 4 : 12,
            ),
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: last || selected
                ? null
                : BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: surge.textSecondary.withValues(alpha: .13),
                        width: 0,
                      ),
                    ),
                  ),
            child: LayoutBuilder(
              builder: (context, limits) {
                final text = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DefaultTextStyle(
                      style: (selected
                              ? context.typography.controlLabel
                              : context.typography.compactRowTitle)
                          .copyWith(color: color),
                      child: label,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      DefaultTextStyle(
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary,
                        ),
                        child: subtitle!,
                      ),
                    ],
                  ],
                );
                final stack =
                    control is SurgeInlineTextFormField &&
                    (limits.maxWidth < 302 ||
                        MediaQuery.textScalerOf(context).scale(14) > 17);
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [text, const SizedBox(height: 6), control],
                  );
                }
                return Row(
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 6),
                    ],
                    Expanded(child: text),
                    if (value != null) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: limits.maxWidth * .62,
                        ),
                        child: DefaultTextStyle(
                          style: context.typography.supporting.copyWith(
                            color: surge.textSecondary,
                          ),
                          child: IconTheme.merge(
                            data: IconThemeData(
                              size: 17,
                              color: surge.textSecondary,
                            ),
                            child: value,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

Widget fadeAndSlideTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  return FadeTransition(
    opacity: CurveTween(curve: Curves.easeInExpo).animate(animation),
    child: FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.0)
          .chain(CurveTween(curve: Curves.easeOutExpo))
          .animate(secondaryAnimation),
      child: const CommonPageTransitionsBuilder().buildTransitions(
        ModalRoute.of(context) as PageRoute,
        context,
        animation,
        secondaryAnimation,
        child,
      ),
    ),
  );
}

Widget overwriteSection(
  BuildContext context, {
  required String title,
  required List<Widget> items,
}) {
  if (!OverwriteGlass.active(context)) {
    return generateSectionV3(title: title, items: items);
  }
  if (items.isEmpty) return const SizedBox.shrink();
  return Column(
    children: [
      ListHeader(title: title, padding: const EdgeInsets.fromLTRB(4, 14, 4, 8)),
      generateSectionV3(items: items),
    ],
  );
}
