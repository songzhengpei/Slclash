import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'config_dialogs.dart';
import 'config_scope_page.dart';

void chooseDefaultRoute(BuildContext context, ConfigScope data) {
  if (data.all || data.readOnly || !data.hasProfile) return;
  String t(String zh, String en) => settingsText(context, zh, en);
  final groups = data.config.field<List?>(['proxy-groups']).value ?? const [];
  final targets = <String>{};
  for (final group in groups.whereType<Map>()) {
    final name = group['name'];
    if (name is String &&
        name.trim().isNotEmpty &&
        !name.contains(RegExp(r'[,\r\n]'))) {
      targets.add(name);
    }
  }
  if (targets.isEmpty) targets.add('PROXY');
  targets.add('DIRECT');
  globalState.showCommonDialog<void>(
    context: context,
    child: ConfigOptionDialog<String>(
      title: t('添加默认出口', 'Add default route'),
      options: [
        for (final name in targets)
          (
            name,
            name == 'DIRECT' ? t('直接连接', 'Direct connection') : 'MATCH,$name',
            name,
          ),
      ],
      onSelect: (name) => data.save({
        'rules': ['MATCH,$name'],
      }),
    ),
  );
}

// Only a strict projection reaches either the dialog or its copyable YAML.
// Provider maps can also contain authorization headers, local paths and payloads.
Map<String, Map<String, String>> ruleProviderSummaries(EffectiveConfig config) {
  final providers = config.field<Map<String, dynamic>>([
    'rule-providers',
  ]).value;
  final result = <String, Map<String, String>>{};
  for (final entry in providers.entries) {
    final item = entry.value;
    if (item is! Map) continue;
    final url = item['url'];
    final uri = url is String ? Uri.tryParse(url) : null;
    final host = uri?.host ?? '';
    result[entry.key] = {
      if (const {'http', 'file', 'inline'}.contains(item['type']))
        'type': item['type'],
      if (const {'domain', 'ipcidr', 'classical'}.contains(item['behavior']))
        'behavior': item['behavior'],
      if (uri != null &&
          const {'http', 'https'}.contains(uri.scheme) &&
          host.isNotEmpty &&
          RegExp(r'^[a-zA-Z0-9.:-]+$').hasMatch(host))
        'url': Uri(scheme: uri.scheme, host: host).toString(),
    };
  }
  return result;
}

class RuleProvidersDialog extends StatelessWidget {
  const RuleProvidersDialog({super.key, required this.providers});
  final Map<String, Map<String, String>> providers;

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    final detail = context.typography.supporting.copyWith(
      color: surge.textSecondary,
    );
    return CommonDialog(
      title: t('规则集', 'Rule sets'),
      actions: configDialogActions(context, confirm: t('关闭', 'Close')),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (providers.isEmpty)
            Text(
              t('当前订阅未配置规则集', 'No rule sets in this profile'),
              style: detail,
            ),
          for (final (i, entry) in providers.entries.indexed) ...[
            if (i > 0)
              Divider(
                height: 0,
                thickness: surge.spacing.hairline,
                color: surge.separator.withValues(alpha: .7),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    entry.key,
                    style: context.typography.rowTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                  Text(
                    [
                      entry.value['type'],
                      entry.value['behavior'],
                    ].nonNulls.join(' · '),
                    style: detail,
                  ),
                  if (entry.value['url'] case final String origin)
                    Text(origin, style: detail),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class EffectiveRulesPage extends StatefulWidget {
  const EffectiveRulesPage({super.key, required this.rules});
  final List<String> rules;

  @override
  State<EffectiveRulesPage> createState() => _EffectiveRulesPageState();
}

class _EffectiveRulesPageState extends State<EffectiveRulesPage> {
  final search = TextEditingController();
  List<int>? matches;
  late final index = widget.rules
      .map((rule) => rule.toLowerCase())
      .toList(growable: false);

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void filter(String text) {
    final query = text.trim().toLowerCase();
    setState(() {
      matches = query.isEmpty
          ? null
          : [
              for (var i = 0; i < index.length; i++)
                if (index[i].contains(query)) i,
            ];
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    final count = matches?.length ?? widget.rules.length;
    final detail = context.typography.supporting.copyWith(
      color: surge.textSecondary,
    );
    return CommonScaffold(
      title: t('生效分流规则', 'Effective rules'),
      backgroundColor: surge.background,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: search,
              textInputAction: TextInputAction.search,
              onChanged: filter,
              decoration: surgeInputDecoration(
                context,
                hintText: t('搜索规则或目标', 'Search rules or targets'),
                prefixIcon: const SlIcon(SurgeIcons.search),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: t('清空搜索', 'Clear search'),
                        icon: const SlIcon(SurgeIcons.close),
                        onPressed: () {
                          search.clear();
                          filter('');
                        },
                      ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
              child: Text(t('$count 条规则', '$count rules'), style: detail),
            ),
          ),
          Expanded(
            child: count == 0
                ? NullStatus(
                    label: matches == null
                        ? t('当前订阅没有分流规则', 'No rules')
                        : t('没有匹配的规则', 'No matching rules'),
                  )
                : ListView.builder(
                    key: ValueKey(search.text),
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      MediaQuery.paddingOf(context).bottom + 16,
                    ),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: count,
                    itemBuilder: (context, position) {
                      final i = matches?[position] ?? position;
                      final rule = widget.rules[i];
                      final radius = Radius.circular(surge.radii.card);
                      return Material(
                        color: surge.card,
                        borderRadius: BorderRadius.vertical(
                          top: position == 0 ? radius : Radius.zero,
                          bottom: position == count - 1 ? radius : Radius.zero,
                        ),
                        child: Column(
                          children: [
                            if (position > 0)
                              Divider(
                                height: 0,
                                indent: 16,
                                thickness: surge.spacing.hairline,
                                color: surge.separator,
                              ),
                            Row(
                              children: [
                                SizedBox(
                                  width: 46,
                                  child: Center(
                                    child: Text('${i + 1}', style: detail),
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    child: Text(
                                      rule,
                                      style: context.typography.technical
                                          .copyWith(color: surge.textPrimary),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: t('复制规则', 'Copy rule'),
                                  icon: SlIcon(
                                    SurgeIcons.copy,
                                    size: 18,
                                    color: surge.textSecondary,
                                  ),
                                  onPressed: () async {
                                    final message = t('已复制', 'Copied');
                                    await Clipboard.setData(
                                      ClipboardData(text: rule),
                                    );
                                    if (context.mounted) {
                                      showSettingsMessage(message);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
