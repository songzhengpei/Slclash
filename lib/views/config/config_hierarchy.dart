import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Card section container with optional scope caption and inline edit toggle.
class ConfigSection extends StatelessWidget {
  const ConfigSection(
    this.title,
    this.rows, {
    super.key,
    this.subtitle,
    this.trailing,
  }) : general = false;

  const ConfigSection.general(
    this.title,
    this.rows, {
    super.key,
    this.subtitle,
    this.trailing,
  }) : general = true;

  final bool general;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4, 14, 0, trailing == null ? 7 : 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Text(
                      title,
                      style: context.typography.sectionTitle.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                    if (subtitle?.isNotEmpty == true)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.badgeLabel.copyWith(
                          color: surge.textSecondary.withValues(alpha: .85),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
        SurgeListSurface(
          child: Column(
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0 &&
                    row is! ConfigNestedGroup &&
                    row is! ConfigEmphasisGroup)
                  Divider(
                    height: 0,
                    indent: 16,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                row,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Compact inline switch rendered inside a profile-scoped section header.
class ProfileEditToggle extends StatelessWidget {
  const ProfileEditToggle({
    super.key,
    required this.editing,
    required this.onChanged,
  });

  final bool editing;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final label = settingsText(
      context,
      editing ? '编辑中' : '编辑',
      editing ? 'Editing' : 'Edit',
    );
    final semantic = settingsText(context, '编辑此订阅配置', 'Edit profile settings');
    return Semantics(
      toggled: editing,
      label: semantic,
      button: true,
      child: Tooltip(
        message: semantic,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => onChanged(!editing),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Text(
                  label,
                  style: context.typography.badgeLabel.copyWith(
                    color: editing ? surge.primary : surge.textSecondary,
                  ),
                ),
                ExcludeSemantics(
                  child: IgnorePointer(
                    child: Transform.scale(
                      scale: .82,
                      child: SurgeSwitch(value: editing, onChanged: onChanged),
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

/// Indented, subtly tinted container for rows subordinate to a master toggle
/// or selector within the same card.
class ConfigNestedGroup extends StatelessWidget {
  const ConfigNestedGroup({
    super.key,
    required this.children,
    this.level = 1,
    this.dimmed = false,
  });

  final List<Widget> children;
  final int level;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = surge.brightness == Brightness.dark;
    final leftIndent = level > 1 ? 24.0 : 14.0;
    final surface = Color.alphaBlend(
      surge.textPrimary.withValues(alpha: dark ? .05 : .03),
      surge.card,
    );
    final content = Container(
      margin: EdgeInsets.fromLTRB(leftIndent, 0, 12, 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: surge.separator.withValues(alpha: dark ? .75 : .6),
          width: surge.spacing.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0 && child is! ConfigNestedGroup)
                Divider(
                  height: 0,
                  indent: 14,
                  endIndent: 14,
                  thickness: surge.spacing.hairline,
                  color: surge.separator.withValues(alpha: .7),
                ),
              child,
            ],
          ],
        ),
      ),
    );
    if (!dimmed) return content;
    return Opacity(opacity: .56, child: content);
  }
}

/// Softly reduces visual emphasis for subordinate rows that remain visible
/// (for example DNS options when DNS is off or sniffing options when off).
class ConfigEmphasisGroup extends StatelessWidget {
  const ConfigEmphasisGroup({
    super.key,
    required this.dimmed,
    required this.children,
  });

  final bool dimmed;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final child in children) ...[
          if (child is! ConfigNestedGroup)
            Divider(
              height: 0,
              indent: 16,
              thickness: surge.spacing.hairline,
              color: surge.separator,
            ),
          child,
        ],
      ],
    );
    if (!dimmed) return column;
    return Opacity(opacity: .54, child: column);
  }
}
