import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

const useR45 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R45');

class ActivityEmpty extends StatelessWidget {
  const ActivityEmpty({
    super.key,
    required this.page,
    required this.filtered,
    required this.label,
  });
  final PageLabel page;
  final bool filtered;
  final String label;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Align(
      alignment: const Alignment(0, -.23),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (filtered)
              SlIcon(SurgeIcons.search, size: 40, color: surge.textSecondary)
            else
              Transform.scale(
                scale: 2,
                child: CustomPaint(
                  size: const Size.square(24),
                  painter: ToolsShortcutGlyph(
                    page,
                    surge.textPrimary.withValues(alpha: .8),
                    ToolsShortcutGlyph.accentOf(context, page)!,
                  ),
                ),
              ),
            SizedBox(height: filtered ? 14 : 26),
            Text(
              filtered ? (zh ? '没有匹配的记录' : 'No matching records') : label,
              textAlign: TextAlign.center,
              style: context.typography.rowTitle.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FollowActivityButton extends StatelessWidget {
  const FollowActivityButton({
    super.key,
    required this.following,
    required this.onTap,
  });
  final bool following;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final label = following
        ? (zh ? '暂停跟随' : 'Pause scrolling')
        : (zh ? '跟随最新' : 'Follow latest');
    return Material(
      color: surge.card,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 15),
          decoration: managementSurfaceDecoration(
            context,
          ).copyWith(borderRadius: BorderRadius.circular(32)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SlIcon(
                following
                    ? SurgeIcons.pause
                    : SurgeIcons.verticalAlignBottom,
                size: 18,
                color: surge.textPrimary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: context.typography.itemLabel.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
