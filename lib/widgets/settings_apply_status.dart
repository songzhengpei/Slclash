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

void showSettingsMessage(String message) => globalState.showNotifier(
  message,
  tag: 'settings-apply',
  compact: true,
  duration: const Duration(milliseconds: 1800),
);

// Reserve room for the back button and the clear action on phones.
String settingsNotice(
  BuildContext context,
  SettingsApplyStatus status,
  String full,
) {
  if ((MediaQuery.maybeSizeOf(context)?.width ?? 800) >= 460) return full;
  String t(String zh, String en) => settingsText(context, zh, en);
  final scope = switch (status.scope) {
    SettingsEditScope.currentProfile => t('当前订阅', 'This profile'),
    SettingsEditScope.allProfiles => t('所有订阅', 'All profiles'),
    SettingsEditScope.device => t('本机', 'Device'),
    null => t('设置', 'Settings'),
  };
  return switch (status.phase) {
    SettingsApplyPhase.deferred => t('$scope已保存，启动后生效', '$scope on start'),
    SettingsApplyPhase.applying => t(
      '$scope · VPN 重连中',
      '$scope · Reconnecting',
    ),
    SettingsApplyPhase.applied
        when status.scope == SettingsEditScope.allProfiles =>
      t('全局覆写已对所有订阅生效', 'All profiles updated'),
    SettingsApplyPhase.applied
        when Localizations.localeOf(context).languageCode != 'zh' =>
      '$scope updated',
    _ => full,
  };
}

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
          previous?.phase == status.phase &&
          previous?.revision == status.revision) {
        return;
      }
      final localContext = globalState.navigatorKey.currentContext ?? context;
      final zh =
          Localizations.maybeLocaleOf(localContext)?.languageCode == 'zh';
      String text(String cn, String en) => zh ? cn : en;
      final message = switch (status.phase) {
        SettingsApplyPhase.applied => switch (status.scope) {
          SettingsEditScope.currentProfile => text(
            '仅对当前订阅生效',
            'Applied to current profile only',
          ),
          SettingsEditScope.allProfiles => text(
            '已作为全局覆写生效（所有订阅）',
            'Applied globally to all profiles',
          ),
          SettingsEditScope.device => text(
            '本机设置已生效',
            'Device settings applied',
          ),
          null => text('设置已生效', 'Settings applied'),
        },
        SettingsApplyPhase.deferred => switch (status.scope) {
          SettingsEditScope.currentProfile => text(
            '已保存至当前订阅，启动后生效',
            'Saved to current profile; applies on start',
          ),
          SettingsEditScope.allProfiles => text(
            '已保存为全局覆写（所有订阅），启动后生效',
            'Saved globally for all profiles; applies on start',
          ),
          SettingsEditScope.device => text(
            '本机设置已保存，启动后生效',
            'Device settings saved; applies on start',
          ),
          null => text(
            '设置已保存，下次启动或恢复时生效',
            'Saved; applies on next start or resume',
          ),
        },
        SettingsApplyPhase.failed =>
          "${text('设置应用失败', 'Settings application failed')}\n${status.error ?? ''}",
        SettingsApplyPhase.applying when status.reconnect =>
          switch (status.scope) {
            SettingsEditScope.currentProfile => text(
              '正在应用至当前订阅，VPN 将短暂重连',
              'Applying to current profile; VPN will briefly reconnect',
            ),
            SettingsEditScope.allProfiles => text(
              '正在应用全局覆写，VPN 将短暂重连',
              'Applying globally to all profiles; VPN will briefly reconnect',
            ),
            SettingsEditScope.device => text(
              '正在应用本机设置，VPN 将短暂重连',
              'Applying device settings; VPN will briefly reconnect',
            ),
            null => text(
              '正在应用设置，VPN 将短暂重连',
              'Applying settings; VPN will briefly reconnect',
            ),
          },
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
              child: SettingsApplyFailureDialog(
                message: status.error ?? message,
              ),
            )
            .then((value) {
              if (value == true) retry();
            });
      } else {
        showSettingsMessage(settingsNotice(localContext, status, message));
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
          submitLabel: settingsText(context, '重试', 'Retry'),
          onCancel: () => Navigator.of(context).pop(false),
          onSubmit: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
}
