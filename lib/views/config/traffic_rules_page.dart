import 'package:fl_clash/common/yaml.dart' as codec;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';

import 'config_field_tile.dart';
import 'config_scope_page.dart';
import 'traffic_rules_views.dart';

String _yaml(EffectiveConfig effective, bool all) => codec.yaml.encode({
  'mode': effective.field<String>(['mode']).value,
  'rules': effective.field<List<String>>(['rules']).value.take(50).toList(),
  'rule-providers': ruleProviderSummaries(effective),
});

class TrafficRulesPage extends StatelessWidget {
  const TrafficRulesPage({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    return ConfigScopePage(
      title: t('流量与规则', 'Traffic & rules'),
      keys: const {'mode', 'rules'},
      yaml: _yaml,
      builder: (context, data) {
        final mode = data.common('mode');
        return [
          if (mode.all)
            ConfigSection.general(t('通用设置', 'General settings'), [
              _ModeCard(mode, live: !data.all && data.hasProfile),
            ]),
          if (!data.all && data.hasProfile)
            ConfigSection(t('订阅配置', 'Profile settings'), [
              if (!mode.all) _ModeCard(mode),
              if (data.config.isMinimalNoRules) _DefaultRoute(data),
              ..._rules(context, data),
            ]),
        ];
      },
    );
  }

  List<Widget> _rules(BuildContext context, ConfigScope data) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final rules = data.config.field<List<String>>(['rules']);
    final providers = ruleProviderSummaries(data.config);
    final count = rules.value.length;
    final empty = t('未配置', 'Not configured');
    void viewRules() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EffectiveRulesPage(rules: rules.value),
      ),
    );
    void viewProviders() => globalState.showCommonDialog<void>(
      context: context,
      child: RuleProvidersDialog(providers: providers),
    );
    return [
      ConfigSelectTile(
        title: t('生效分流规则', 'Effective rules'),
        subtitle: 'rules',
        readOnly: data.readOnly,
        onView: viewRules,
        value: count == 0 ? empty : t('$count 条', '$count'),
        source: rules.source,
        onReset: data.reset('rules'),
        onTap: viewRules,
      ),
      ConfigSelectTile(
        title: t('规则集', 'Rule sets'),
        subtitle: 'rule-providers',
        readOnly: data.readOnly,
        onView: viewProviders,
        value: providers.isEmpty
            ? empty
            : t('${providers.length} 个', '${providers.length}'),
        onTap: viewProviders,
      ),
    ];
  }
}

class _ModeCard extends ConsumerWidget {
  const _ModeCard(this.data, {this.live = false});
  final ConfigScope data;
  final bool live;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    final mode = data.config.field<String>(['mode']);
    final reset = data.reset('mode');
    final selected = live ? ref.watch(effectiveModeProvider).name : mode.value;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        Text(
                          t('代理模式', 'Proxy mode'),
                          style: context.typography.rowTitle.copyWith(
                            color: surge.textPrimary,
                          ),
                        ),
                        if (mode.overridden) ConfigSourceBadge(mode.source),
                      ],
                    ),
                    Text(
                      'mode',
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (reset == null)
                const SizedBox(height: kMinInteractiveDimension)
              else
                TextButton(
                  onPressed: reset,
                  child: Text(t(data.resetLabel, 'Reset')),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SurgeSegmentedControl<String>(
            value: selected,
            height: 50,
            items: [
              SurgeSegmentedItem(value: 'rule', label: t('规则', 'Rule')),
              SurgeSegmentedItem(value: 'global', label: t('全局', 'Global')),
              SurgeSegmentedItem(value: 'direct', label: t('直连', 'Direct')),
            ],
            onChanged: (next) {
              if (next == selected) return;
              // The main control follows the dashboard. The shared editor must
              // never clear a profile-specific mode, including a YAML patch.
              if (live) {
                ref
                    .read(setupActionProvider.notifier)
                    .changeMode(Mode.values.byName(next));
                return;
              }
              data.save({'mode': next});
            },
          ),
        ],
      ),
    );
  }
}

class _DefaultRoute extends StatelessWidget {
  const _DefaultRoute(this.data);
  final ConfigScope data;

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('当前订阅没有分流规则', 'This profile has no routing rules'),
            style: context.typography.rowTitle.copyWith(
              color: surge.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            t(
              '规则模式下缺少分流规则时，流量可能不会按预期走代理。可为当前订阅添加一条可随时撤销的默认出口规则（不修改订阅原文）。',
              'Traffic may bypass the proxy in rule mode. Add a default route for this profile. You can undo it anytime without changing the original.',
            ),
            style: context.typography.supporting.copyWith(
              color: surge.textSecondary,
            ),
          ),
          if (!data.readOnly)
            TextButton(
              onPressed: () => chooseDefaultRoute(context, data),
              child: Text(t('添加默认出口', 'Add default route')),
            ),
        ],
      ),
    );
  }
}
