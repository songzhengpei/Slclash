import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/state.dart';

String settingsText(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

/// Uses the app's transient notification and error-dialog system. No page row.
class SettingsApplyFeedback extends ConsumerWidget {
  const SettingsApplyFeedback({super.key, required this.child, this.onMessage});
  final Widget child;
  final void Function(String message, VoidCallback? retry)? onMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(settingsApplyProvider, (previous, status) {
      if (!ref.read(initProvider)) return;
      if (status.phase == SettingsApplyPhase.deferred &&
          previous?.phase == status.phase) {
        return;
      }
      final localContext = globalState.navigatorKey.currentContext ?? context;
      final zh =
          Localizations.maybeLocaleOf(localContext)?.languageCode == 'zh';
      String text(String cn, String en) => zh ? cn : en;
      final recovery = [
        switch (status.recovery) {
          RuntimeRecovery.confirmed => text(
            '服务已确认恢复到上次提交。',
            'The service confirmed the previous configuration.',
          ),
          RuntimeRecovery.failed => text(
            '服务回退失败，请重连并核对运行配置。',
            'Service restore failed. Reconnect and check runtime settings.',
          ),
          RuntimeRecovery.unknown => text(
            '当前服务状态尚未核实。',
            'Service state is unverified.',
          ),
        },
        if (status.preferencesRestored == false)
          text(
            '本地设置恢复失败，请核对已保存的内容。',
            'Local restore failed. Check saved settings.',
          )
        else if (status.preferencesRestored == true)
          text(
            '本地设置已回退，后续修改保留。',
            'Local settings rolled back. Later edits were kept.',
          ),
      ].join('\n');
      final message = switch (status.phase) {
        SettingsApplyPhase.applied => text(
          '设置已提交，运行结果待核对',
          'Settings submitted. Check runtime results.',
        ),
        SettingsApplyPhase.partial => text(
          '设置仅部分生效，请核对监听或提供方状态',
          'Partially applied. Check listeners and providers.',
        ),
        SettingsApplyPhase.deferred => text(
          '设置待应用，启动或恢复后核对',
          'Pending. Check after start or resume.',
        ),
        SettingsApplyPhase.failed =>
          "${text('设置应用失败', 'Settings application failed')}\n$recovery",
        SettingsApplyPhase.applying when status.reconnect => text(
          '正在应用设置，VPN 将短暂重连',
          'Applying settings; VPN will briefly reconnect',
        ),
        _ => null,
      };
      if (message == null) return;
      void retry() {
        if (context.mounted) ref.read(settingsApplyProvider.notifier).retry();
      }

      if (onMessage != null) {
        onMessage!(
          message,
          status.phase == SettingsApplyPhase.failed ? retry : null,
        );
      } else if (status.phase == SettingsApplyPhase.failed) {
        globalState
            .showCommonDialog<bool>(
              child: SettingsApplyFailureDialog(message: recovery),
            )
            .then((value) {
              if (value == true) retry();
            });
      } else {
        globalState.showNotifier(message);
      }
    });
    return child;
  }
}

/// Matches the project/core link dialogs on the About page.
class SettingsApplyFailureDialog extends StatelessWidget {
  const SettingsApplyFailureDialog({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => CommonDialog(
    title: settingsText(context, '设置应用失败', 'Settings application failed'),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        InputDecorator(
          decoration: surgeInputDecoration(
            context,
            contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          ),
          child: Text(message, style: context.typography.body),
        ),
        SurgeDialogActionRow(
          cancelLabel: settingsText(context, '关闭', 'Close'),
          submitLabel: settingsText(
            context,
            '应用当前设置',
            'Apply current settings',
          ),
          onCancel: () => Navigator.of(context).pop(false),
          onSubmit: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
}
