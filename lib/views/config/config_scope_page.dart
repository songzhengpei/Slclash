import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';
import 'config_field_tile.dart';
import 'config_override_actions.dart';
import 'yaml_override_actions.dart';

class ConfigScope {
  const ConfigScope(this.config, this.effective, this.all, this.modified, this.save);

  final EffectiveConfig config, effective;
  final bool all;
  final Set<String> modified;
  final ValueChanged<Map<String, dynamic>> save;

  String get resetLabel => all ? '清除覆写' : '恢复原值';
  VoidCallback? reset(String key) => modified.contains(key) ? () => save({key: null}) : null;
}

class ConfigScopePage extends ConsumerStatefulWidget {
  const ConfigScopePage({
    super.key,
    required this.title,
    required this.keys,
    required this.clearMessage,
    required this.builder,
    this.yaml,
  });

  final String title;
  final Set<String> keys;
  final String Function(bool all) clearMessage;
  final List<Widget> Function(BuildContext context, ConfigScope data) builder;
  final String Function(EffectiveConfig effective, bool all)? yaml;

  @override
  ConsumerState<ConfigScopePage> createState() => _ConfigScopePageState();
}

class _ConfigScopePageState extends ConsumerState<ConfigScopePage> {
  int? sharedFor;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final id = profile?.id;
    final all = profile == null || sharedFor == id;
    final edits = ref.watch(configOverridesProvider);
    final actual = profile == null ? null : ref.watch(effectiveConfigProvider);
    final effective = profile == null
        ? synthesizeEffectiveConfig(
            source: const {},
            overrides: edits,
            patch: defaultClashConfig.copyWith(mode: ref.watch(patchClashConfigProvider.select((p) => p.mode))),
          )
        : actual?.value;
    final owner = effective?.scopeKey;
    final local = edits.profiles[owner];
    final shared = all && local != null ? ref.watch(sharedEffectiveConfigProvider) : null;
    final config = shared == null ? effective : shared.value;
    final ready =
        effective != null &&
        config != null &&
        actual?.hasError != true &&
        shared?.hasError != true &&
        config.scopeKey == owner &&
        (owner == null || owner.startsWith('$id:'));
    final fields = all ? edits.global : local?.fields ?? const <String, dynamic>{};
    final modified = {
      ...fields.keys.where(widget.keys.contains),
      if (!all && local != null && widget.keys.contains('mode'))
        ...local.routingPatch.keys.where(widget.keys.contains),
    };
    final surge = SurgeTheme.of(context);
    String t(String zh, String en) => settingsText(context, zh, en);
    void save(Map<String, dynamic> changes) {
      if (!mounted || ref.read(currentProfileProvider)?.id != id) return;
      editConfigOverrides(ref, id, all, all ? null : owner, changes);
    }

    final clear = t('清空覆写', 'Clear overrides');
    return CommonScaffold(
      backgroundColor: surge.background,
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 4,
        leading: SlAppBarIconButton(
          icon: SurgeIcons.back,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(widget.title, style: context.typography.appBarTitle),
        ),
        actions: [
          if (widget.yaml != null && profile != null)
            TextButton(
              onPressed: ready
                  ? () => globalState.showCommonDialog<void>(
                      context: context,
                      child: ConfigYamlDialog(yaml: widget.yaml!(effective, all)),
                    )
                  : null,
              child: const Text('YAML'),
            ),
          if (modified.isNotEmpty && ready)
            TextButton(
              onPressed: () async {
                if (await confirmOverrideAction(context, clear, widget.clearMessage(all))) {
                  save({for (final key in modified) key: null});
                }
              },
              child: Text(clear),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (profile != null)
            ConfigScopeBar(
              profileName: profile.realLabel,
              global: all,
              onChanged: (value) => setState(() => sharedFor = value ? id : null),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                t('当前未选择订阅，以下修改将作为所有订阅共用设置', 'No profile selected. Overrides apply to all profiles.'),
                style: context.typography.supporting.copyWith(color: surge.textSecondary),
              ),
            ),
          if (ready)
            ...widget.builder(context, ConfigScope(config, effective, all, modified, save))
          else if (actual?.isLoading == true || shared?.isLoading == true)
            const LinearProgressIndicator()
          else
            TextButton(
              onPressed: () {
                ref.invalidate(effectiveConfigProvider);
                ref.invalidate(sharedEffectiveConfigProvider);
              },
              child: Text(t('无法读取订阅，点此重试', 'Unable to read profile. Retry')),
            ),
        ],
      ),
    );
  }
}

class ConfigSection extends StatelessWidget {
  const ConfigSection(this.title, this.rows, {super.key});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 0, 7),
          child: Text(title, style: context.typography.sectionTitle.copyWith(color: surge.textSecondary)),
        ),
        SurgeListSurface(
          child: Column(
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0)
                  Divider(height: 0, indent: 16, thickness: surge.spacing.hairline, color: surge.separator),
                row,
              ],
            ],
          ),
        ),
      ],
    );
  }
}
