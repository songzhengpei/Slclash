import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/services/backup/unified_backup_service.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'config/config_dialogs.dart';

class BackupRestorePreviewDialog extends StatefulWidget {
  const BackupRestorePreviewDialog({
    super.key,
    required this.prepared,
    required this.strategy,
    this.fileName,
  });

  final PreparedRestore prepared;
  final RestoreStrategy strategy;
  final String? fileName;

  @override
  State<BackupRestorePreviewDialog> createState() =>
      _BackupRestorePreviewState();
}

class _BackupRestorePreviewState extends State<BackupRestorePreviewDialog> {
  late RestoreStrategy selected = widget.strategy;

  String _summary(bool zh) {
    final archive = widget.prepared;
    final count = archive.subscriptions;
    final profiles = count == 1 ? '1 subscription' : '$count subscriptions';
    if (archive.includesSettings) {
      return zh
          ? '此备份包含 $count 份订阅及应用设置，恢复后将一并应用。'
          : 'This backup contains $profiles and app settings. Both will be restored.';
    }
    if (archive.includesPolicies) {
      return zh
          ? '此备份包含 $count 份订阅及覆写策略，不会改动本机应用设置。'
          : 'This backup contains $profiles and policies. App settings will stay unchanged.';
    }
    return zh
        ? '此备份仅包含 $count 份订阅，不会改动本机应用设置。'
        : 'This backup only contains $profiles. App settings will stay unchanged.';
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final secondary = type.supporting.copyWith(color: surge.textSecondary);
    final replace = selected == RestoreStrategy.override;

    Widget option(RestoreStrategy strategy, String title, String description) {
      final active = selected == strategy;
      const radius = BorderRadius.all(Radius.circular(14));
      return ClipRRect(
        borderRadius: radius,
        child: Material(
          color: active ? surge.selectedFill : Colors.transparent,
          child: ListTile(
            selected: active,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            title: Text(
              title,
              style: type.rowTitle.copyWith(color: surge.textPrimary),
            ),
            subtitle: Text(description, style: secondary),
            trailing: active
                ? SlIcon(SurgeIcons.confirm, color: surge.primary, size: 20)
                : null,
            onTap: () => setState(() => selected = strategy),
          ),
        ),
      );
    }

    return CommonDialog(
      title: zh ? '恢复备份' : 'Restore backup',
      actions: configDialogActions(
        context,
        confirm: zh ? '恢复' : 'Restore',
        onSave: () => Navigator.pop(context, selected),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            _summary(zh),
            style: type.body.copyWith(color: surge.textPrimary),
          ),
          if (widget.fileName case final name?)
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: secondary,
            ),
          option(
            RestoreStrategy.compatible,
            zh ? '合并' : 'Merge',
            zh
                ? '保留备份之外的本机订阅。'
                : 'Keep local subscriptions missing from this backup.',
          ),
          option(
            RestoreStrategy.override,
            zh ? '覆盖' : 'Replace',
            zh
                ? '用备份替换本机的订阅列表。'
                : 'Replace the local subscription list with this backup.',
          ),
          if (widget.prepared.includesPolicies)
            Text(
              replace
                  ? (zh
                        ? '同时替换本机脚本、规则和自定义代理组。'
                        : 'Scripts, rules and custom groups will also be replaced.')
                  : (zh
                        ? '同时合并脚本、规则和自定义代理组。'
                        : 'Scripts, rules and custom groups will also be merged.'),
              style: secondary,
            ),
        ],
      ),
    );
  }
}
