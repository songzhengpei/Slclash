import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:collection/collection.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../renewal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'groups.dart';
import 'rules.dart';
import 'widgets.dart';

// Verify the normalized source again after confirmation. Unsupported options
// must never silently disappear just because the template omits them.
bool canFillCustomData(ClashConfig source, Map<String, dynamic> raw) {
  final rules = raw['rules'] ?? const [];
  final groups = raw['proxy-groups'] ?? const [];
  if (rules is! List ||
      groups is! List ||
      rules.length != source.rules.length ||
      groups.length != source.proxyGroups.length) {
    return false;
  }
  for (var i = 0; i < rules.length; i++) {
    final text = rules[i];
    if (text is! String) return false;
    final fields = text.split(',').map((field) => field.trim()).toList();
    fields[0] = fields.first.toUpperCase();
    final submitted = source.rules[i].rawValue
        .split(',')
        .map((field) => field.trim());
    if (!const IterableEquality<String>().equals(fields, submitted)) {
      return false;
    }
  }
  for (var i = 0; i < groups.length; i++) {
    final group = source.proxyGroups[i].toJson()
      ..removeWhere(
        (key, value) =>
            value == null || const {'id', 'order', 'profileId'}.contains(key),
      );
    if (!const DeepCollectionEquality().equals(groups[i], group)) return false;
  }
  return true;
}

class CustomContent extends ConsumerWidget {
  const CustomContent({super.key, this.renewal = useR47});
  final bool renewal;

  Future<void> _handleUseDefault(WidgetRef ref, int profileId) async {
    final context = ref.context;
    final source = ref.read(clashConfigProvider(profileId)).asData?.value;
    final groups = ref.read(proxyGroupsProvider(profileId)).asData?.value;
    final rules = ref.read(profileCustomRulesProvider(profileId)).asData?.value;
    if (source == null ||
        groups == null ||
        rules == null ||
        (source.proxyGroups.isEmpty && source.rules.isEmpty)) {
      context.showNotifier(context.appLocalizations.notReady);
      return;
    }
    final groupCount = source.proxyGroups.length;
    final ruleCount = source.rules.length;
    final confirmed = await globalState.showMessage(
      title: context.appLocalizations.quickFill,
      danger: groups.isNotEmpty || rules.isNotEmpty,
      confirmText: overwriteCopy(context, '确认填充', 'Fill'),
      message: TextSpan(
        text: overwriteCopy(
          context,
          '将用这份订阅中的 $groupCount 个代理组和 $ruleCount 条规则，替换它的全部自定义代理组和规则。订阅原文和其他订阅不受影响。',
          'Replace all custom groups and rules for this profile with $groupCount groups and $ruleCount rules from its source. The source and other profiles stay unchanged.',
        ),
      ),
    );
    if (!context.mounted || confirmed != true) return;
    if (ProfileIdProvider.of(context)?.profileId != profileId ||
        ref.read(clashConfigProvider(profileId)).asData?.value != source) {
      context.showNotifier(context.appLocalizations.notReady);
      return;
    }
    Map<String, dynamic>? raw;
    try {
      raw = await coreController.getConfig(profileId);
    } catch (_) {
      // The read error can contain private source data.
    }
    if (!context.mounted ||
        ModalRoute.isCurrentOf(context) == false ||
        ProfileIdProvider.of(context)?.profileId != profileId) {
      return;
    }
    if (raw == null || !canFillCustomData(source, raw)) {
      await globalState.showMessage(
        title: context.appLocalizations.quickFill,
        cancelable: false,
        message: TextSpan(
          text: overwriteCopy(
            context,
            '订阅内容已变化或无法完整转换。已保留原设置，可在运行配置中查看完整内容。',
            'The source changed or cannot be converted without loss. Your settings were kept. See Runtime configuration for details.',
          ),
        ),
      );
      return;
    }
    await persistOverwrite(
      context,
      () => database.setProfileCustomData(
        profileId,
        source.proxyGroups,
        source.rules,
        expectedGroups: groups,
        expectedRules: rules,
      ),
    );
  }

  void _handleToProxyGroupsView(BuildContext context, int profileId) {
    BaseNavigator.push(
      context,
      CustomProxyGroupsView(profileId, renewal: renewal),
    );
  }

  void _handleToRulesView(BuildContext context, int profileId) {
    BaseNavigator.push(context, CustomRulesView(profileId, renewal: renewal));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    ref.listen(proxyGroupsProvider(profileId), (_, _) {});
    ref.listen(profileCustomRulesProvider(profileId), (_, _) {});
    ref.listen(customOverwriteDateProvider(profileId), (_, _) {});
    final proxyGroupNum =
        ref.watch(proxyGroupsCountProvider(profileId)).value ?? -1;
    final ruleNum = ref.watch(customRulesCountProvider(profileId)).value ?? -1;
    final vm2 = ref.watch(
      clashConfigProvider(profileId).select((state) {
        final clashConfig = state.value;
        return VM2(
          clashConfig?.proxyGroups.isNotEmpty ?? false,
          clashConfig?.rules.isNotEmpty ?? false,
        );
      }),
    );
    final hasDefaultGroups = vm2.a;
    final hasDefaultRules = vm2.b;
    return SliverMainAxisGroup(
      slivers: [
        if (renewal)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SurgeListSurface(
                child: Column(
                  children: [
                    OverwriteLink(
                      label: appLocalizations.proxyGroup,
                      subtitle: overwriteCopy(
                        context,
                        '管理组内节点与选择策略',
                        'Manage group members and selection strategies',
                      ),
                      value: proxyGroupNum < 0 ? null : '$proxyGroupNum',
                      onTap: () => _handleToProxyGroupsView(context, profileId),
                    ),
                    Divider(
                      height: 0,
                      indent: 16,
                      color: SurgeTheme.of(context).separator,
                    ),
                    OverwriteLink(
                      label: appLocalizations.rule,
                      subtitle: overwriteCopy(
                        context,
                        '按顺序匹配流量并指定目标',
                        'Match traffic in order and choose its destination',
                      ),
                      value: ruleNum < 0 ? null : '$ruleNum',
                      onTap: () => _handleToRulesView(context, profileId),
                    ),
                  ],
                ),
              ),
            ),
          )
        else ...[
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          SliverToBoxAdapter(
            child: OverwriteSectionHeader(label: appLocalizations.custom),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SurgeCard(
                shadow: false,
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _CustomNavigationRow(
                      label: appLocalizations.proxyGroup,
                      icon: SurgeIcons.proxyGroup,
                      count: proxyGroupNum,
                      onTap: () {
                        _handleToProxyGroupsView(context, profileId);
                      },
                    ),
                    Divider(
                      height: 1,
                      indent: 52,
                      color: SurgeTheme.of(context).separator,
                    ),
                    _CustomNavigationRow(
                      label: appLocalizations.rule,
                      icon: SurgeIcons.rule,
                      count: ruleNum,
                      onTap: () {
                        _handleToRulesView(context, profileId);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
        if ((proxyGroupNum == 0 && hasDefaultGroups) ||
            (ruleNum == 0 && hasDefaultRules) ||
            kDebugMode)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SurgeActionCard(
                  variant: SurgeActionCardVariant.tonal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(appLocalizations.configDataDetected),
                      ),
                      const SizedBox(width: 12),
                      SoftOsActionTextButton(
                        onPressed: () {
                          _handleUseDefault(ref, profileId);
                        },
                        label: appLocalizations.quickFill,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CustomNavigationRow extends StatelessWidget {
  const _CustomNavigationRow({
    required this.label,
    required this.icon,
    required this.count,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgePressable(
      onTap: onTap,
      scaleFeedback: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            SlIcon(icon, size: 20, color: surge.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: context.typography.rowTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
            SoftOsStatusPill(
              width: 44,
              child: Text(
                '$count',
                style: context.typography.badgeLabel.copyWith(
                  color: surge.primary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SlIcon(SurgeIcons.forward, size: 18, color: surge.textSecondary),
          ],
        ),
      ),
    );
  }
}
