import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rules.dart';
import 'runtime_task_row.dart';
import 'scripts.dart';
import 'settings_groups.dart';

/// Subscription-specific shortcuts reuse the editor that owns those changes.
/// Selecting a different profile here never changes the active VPN profile.
class SubscriptionActionsView extends ConsumerWidget {
  const SubscriptionActionsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final profiles = ref.watch(profilesProvider);
    final id = ref.watch(currentProfileIdProvider);
    Widget row(Profile profile) => RuntimeTaskRow(
      icon: SurgeIcons.tune,
      title: profile.realLabel,
      value: profile.id == id ? t('当前订阅', 'Current') : '',
      onTap: () {
        if (ref.read(profileProvider(profile.id)) == null) return;
        BaseNavigator.push(context, OverwriteView(profileId: profile.id));
      },
    );
    return CommonScaffold(
      title: t('订阅覆写与脚本', 'Profiles & scripts'),
      backgroundColor: SurgeTheme.of(context).background,
      body: SettingsGroups(
        titles: [
          t('选择要修改的订阅', 'Choose a profile'),
          t('规则与脚本', 'Rules & scripts'),
        ],
        groups: [
          [
            if (profiles.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(t('请先添加订阅', 'Add a profile first')),
              ),
            for (final profile in profiles.where((p) => p.id == id))
              row(profile),
            for (final profile in profiles.where((p) => p.id != id))
              row(profile),
          ],
          [
            RuntimeTaskRow(
              icon: SurgeIcons.library,
              title: t('全局附加规则', 'Additional rules'),
              value: '',
              onTap: () => BaseNavigator.push(context, const AddedRulesView()),
            ),
            RuntimeTaskRow(
              icon: SurgeIcons.rocket,
              title: t('管理脚本', 'Manage scripts'),
              value: '',
              onTap: () => BaseNavigator.push(context, const ScriptsView()),
            ),
          ],
        ],
      ),
    );
  }
}
