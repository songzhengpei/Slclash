part of 'list.dart';

class _SurgeListItemRow extends StatelessWidget {
  const _SurgeListItemRow({
    super.key,
    required this.title,
    required this.contentPadding,
    required this.minVerticalPadding,
    required this.titleAlignment,
    this.subtitle,
    this.leading,
    this.trailing,
    this.dense,
    this.visualDensity,
    this.backgroundColor,
    this.titleTextStyle,
    this.subtitleTextStyle,
    this.horizontalTitleGap,
    this.minTileHeight,
    this.onTap,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool? dense;
  final VisualDensity? visualDensity;
  final Color? backgroundColor;
  final TextStyle? titleTextStyle;
  final TextStyle? subtitleTextStyle;
  final double? horizontalTitleGap;
  final double? minTileHeight;
  final double minVerticalPadding;
  final EdgeInsets contentPadding;
  final ListTileTitleAlignment titleAlignment;
  final VoidCallback? onTap;

  double get _baseMinHeight {
    if (minTileHeight != null) {
      return minTileHeight!;
    }
    if (dense == true) {
      return subtitle == null ? 48 : 60;
    }
    return subtitle == null ? 56 : 68;
  }

  CrossAxisAlignment get _rowAlignment {
    return switch (titleAlignment) {
      ListTileTitleAlignment.top => CrossAxisAlignment.start,
      ListTileTitleAlignment.bottom => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };
  }

  EdgeInsets get _effectivePadding {
    final adjustment = visualDensity?.baseSizeAdjustment ?? Offset.zero;
    final verticalAdjustment = adjustment.dy / 2;
    return contentPadding.copyWith(
      top: contentPadding.top + minVerticalPadding + verticalAdjustment,
      bottom: contentPadding.bottom + minVerticalPadding + verticalAdjustment,
    );
  }

  TextStyle _titleStyle(BuildContext context, SurgeTheme surge) {
    return titleTextStyle ??
        context.typography.rowTitle.copyWith(color: surge.textPrimary);
  }

  TextStyle _subtitleStyle(BuildContext context, SurgeTheme surge) {
    return subtitleTextStyle ??
        context.typography.supporting.copyWith(color: surge.textSecondary);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final effectiveMinHeight =
        (_baseMinHeight + (visualDensity?.baseSizeAdjustment.dy ?? 0))
            .clamp(0.0, double.infinity)
            .toDouble();
    final gap = horizontalTitleGap ?? 12;

    return SurgePressable(
      onTap: onTap,
      scaleFeedback: false,
      overlayInsets: EdgeInsets.symmetric(vertical: surge.spacing.hairline),
      overlayBaseColor: backgroundColor ?? surge.card,
      child: Material(
        color: backgroundColor ?? Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: effectiveMinHeight),
          child: Padding(
            padding: _effectivePadding,
            child: Row(
              crossAxisAlignment: _rowAlignment,
              children: [
                if (leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(color: surge.primary, size: 21),
                    child: leading!,
                  ),
                  SizedBox(width: gap),
                ],
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: _titleStyle(context, surge),
                    child: subtitle == null
                        ? title
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              const SizedBox(height: 3),
                              DefaultTextStyle.merge(
                                style: _subtitleStyle(context, surge),
                                child: subtitle!,
                              ),
                            ],
                          ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  IconTheme.merge(
                    data: IconThemeData(color: surge.textSecondary, size: 21),
                    child: trailing!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SurgeSwitch extends StatelessWidget {
  const SurgeSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.glass = false,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final enabled = onChanged != null;
    final glassOff = glass && enabled && !value;
    final (knobColor, trackColor) = switch ((enabled, value, glass)) {
      (false, _, _) => (
        surge.textSecondary.withValues(alpha: 0.5),
        surge.textSecondary.withValues(alpha: 0.1),
      ),
      (true, true, _) => (
        surge.semantic.state.onToggleActive,
        surge.semantic.state.toggleActive,
      ),
      (true, false, true) =>
        Theme.of(context).brightness == Brightness.dark
            ? const (Color(0xFFE1E1E1), Color(0xFF626262))
            : const (Colors.white, Color(0xFF898989)),
      (true, false, false) => (surge.elevatedCard, surge.fill),
    };
    final knobAlign = value ? Alignment.centerRight : Alignment.centerLeft;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SurgeMotion.reveal;

    return Semantics(
      toggled: value,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: AnimatedContainer(
          key: ValueKey(duration),
          duration: duration,
          curve: SurgeMotion.stateCurve,
          width: 48,
          height: 28,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: trackColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: value
                  ? Colors.transparent
                  : surge.separator.withValues(alpha: 0.8),
              width: 0.5,
            ),
          ),
          child: AnimatedAlign(
            duration: duration,
            curve: SurgeMotion.stateCurve,
            alignment: knobAlign,
            child: AnimatedContainer(
              duration: duration,
              curve: SurgeMotion.stateCurve,
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: knobColor,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: surge.shadow.withValues(
                      alpha: glassOff ? 0.20 : 0.65,
                    ),
                    blurRadius: glassOff ? 3 : 5,
                    offset: glassOff ? const Offset(0, 1) : const Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
