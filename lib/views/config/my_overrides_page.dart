import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_field_tile.dart';
import 'override_labels.dart';
import 'yaml_override_actions.dart';

class MyOverridesPage extends ConsumerStatefulWidget {
  const MyOverridesPage({super.key});

  @override
  ConsumerState<MyOverridesPage> createState() => _MyOverridesPageState();
}

class _MyOverridesPageState extends ConsumerState<MyOverridesPage> {
  bool global = false;
  bool opening = false;

  Future<void> _view(YamlOverrideActions actions, bool original) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      await actions.view(original: original);
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  // A null scope is the shared store. Never use it for an unowned profile.
  void _update(String? scope, ConfigOverrides Function(ConfigOverrides) change) {
    if (!mounted || global != (scope == null)) return;
    if (!global && ref.read(overrideScopeProvider).asData?.value != scope) return;
    final current = ref.read(configOverridesProvider);
    ref.read(configOverridesProvider.notifier).value = change(current);
  }

  Future<void> _clear(String? scope) async {
    if (!global && scope == null) return;
    final accepted = await confirmOverrideAction(
      context,
      '清空覆写',
      global ? '清空所有订阅共用的覆写设置？各订阅单独的修改将保留。' : '清空当前订阅的设置修改和覆写 YAML？订阅原文和共用设置将保留。',
    );
    if (accepted) _update(scope, (data) => data.clearScope(scope));
  }

  Future<void> _clearPatch(String scope) async {
    if (await confirmOverrideAction(context, '清除覆写 YAML', '仅清除当前订阅的覆写 YAML，保留其他设置修改？')) {
      _update(scope, (data) => data.setYamlPatch(scope, null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final owner = global || profile == null ? null : ref.watch(overrideScopeProvider);
    final scope = owner?.asData?.value;
    final data = ref.watch(configOverridesProvider);
    final local = data.profiles[scope];
    final fields = global ? data.global : local?.fields ?? const <String, dynamic>{};
    final hasPatch = local?.yamlPatch != null;
    final keys = [
      ...overrideLabels.keys.where(fields.containsKey),
      ...(fields.keys.where((key) => !overrideLabels.containsKey(key)).toList()..sort()),
    ];
    final surge = SurgeTheme.of(context);
    Widget notice(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Text(text, style: context.typography.supporting.copyWith(color: surge.textSecondary)),
    );

    Widget documents() {
      final actions = YamlOverrideActions(ref, profile!, scope);
      return _Section('配置源码与高级覆写', [
        ConfigSelectTile(
          title: '查看最终生效 YAML',
          subtitle: '包括订阅原文、自动补全和覆写',
          value: '只读',
          onTap: () => _view(actions, false),
        ),
        ConfigSelectTile(
          title: '查看订阅原文',
          subtitle: '本机保存的原始 YAML',
          value: '只读',
          onTap: () => _view(actions, true),
        ),
        ConfigSelectTile(
          title: '编辑覆写 YAML（高级）',
          subtitle: hasPatch ? '当前订阅生效 · 长按清除' : '仅对当前订阅生效，不改写原文',
          source: hasPatch ? FieldSource.profileOverride : null,
          onTap: actions.edit,
          onReset: hasPatch && scope != null ? () => _clearPatch(scope) : null,
        ),
      ]);
    }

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
          child: Text('我的修改与 YAML', style: context.typography.appBarTitle),
        ),
        actions: [
          if (keys.isNotEmpty || hasPatch)
            TextButton(onPressed: () => _clear(scope), child: const Text('清空覆写')),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          ConfigScopeBar(
            profileName: profile?.realLabel ?? '未选择',
            global: global,
            onChanged: (value) => setState(() => global = value),
          ),
          if (!global && profile == null)
            notice('请先选择订阅，再查看当前订阅的修改与 YAML。')
          else if (owner?.hasError == true)
            TextButton(
              onPressed: () => ref.invalidate(overrideScopeProvider),
              child: const Text('无法读取订阅，点击重试'),
            )
          else if (owner?.isLoading == true)
            const LinearProgressIndicator()
          else ...[
            _Section('已修改的设置', [
              if (keys.isEmpty)
                notice(
                  global
                      ? '暂无所有订阅共用的覆写设置。'
                      : hasPatch
                      ? '仅修改了覆写 YAML，可在下方查看。'
                      : '当前订阅暂无修改，完全跟随原配置。',
                ),
              for (final key in keys)
                _OverrideRow(
                  name: key,
                  preview: overridePreview(key, fields[key]),
                  restore: () => _update(scope, (data) => data.clearField(key, scope: scope)),
                ),
            ]),
            if (!global) documents(),
            if (opening) const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.rows);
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i != 0)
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

class _OverrideRow extends StatelessWidget {
  const _OverrideRow({required this.name, required this.preview, required this.restore});
  final String name, preview;
  final VoidCallback restore;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(overrideLabels[name] ?? name, style: type.rowTitle.copyWith(color: surge.textPrimary)),
                  Text(name, style: type.supporting.copyWith(color: surge.textSecondary)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .22),
            child: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.supporting.copyWith(color: surge.textSecondary),
            ),
          ),
          TextButton(onPressed: restore, child: const Text('恢复')),
        ],
      ),
    );
  }
}
