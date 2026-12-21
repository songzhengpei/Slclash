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
    this.onClear,
  });
  final PageLabel page;
  final bool filtered;
  final VoidCallback? onClear;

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
              filtered
                  ? (zh ? '没有匹配的记录' : 'No matching records')
                  : switch (page) {
                      PageLabel.requests => zh ? '还没有请求记录' : 'No requests yet',
                      PageLabel.connections =>
                        zh ? '当前没有连接' : 'No active connections',
                      PageLabel.logs => zh ? '还没有运行日志' : 'No logs yet',
                      _ => zh ? '暂无记录' : 'No records yet',
                    },
              textAlign: TextAlign.center,
              style: context.typography.rowTitle.copyWith(
                color: surge.textSecondary,
              ),
            ),
            if (filtered && onClear != null)
              TextButton(
                onPressed: onClear,
                child: Text(zh ? '清除筛选' : 'Clear filters'),
              ),
          ],
        ),
      ),
    );
  }
}

// Keep the raw log level as the filter and export key.
String activityLevel(BuildContext context, LogLevel level) {
  if (Localizations.localeOf(context).languageCode != 'zh') return level.name;
  return switch (level) {
    LogLevel.debug => '调试',
    LogLevel.info => '信息',
    LogLevel.warning => '警告',
    LogLevel.error => '错误',
    LogLevel.silent => '静默',
  };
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
                following ? SurgeIcons.pause : SurgeIcons.verticalAlignBottom,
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
