import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_field_tile.dart';
import 'dns_editors.dart';

class DnsPage extends ConsumerWidget {
  const DnsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    if (profile == null) {
      return const CommonScaffold(
        title: 'DNS',
        body: Center(child: Text('请先选择订阅，再查看 DNS 设置。')),
      );
    }
    return ScaffoldMessenger(
      key: ValueKey(profile.id),
      child: _DnsSettings(profile),
    );
  }
}

class _DnsSettings extends ConsumerStatefulWidget {
  const _DnsSettings(this.profile);
  final Profile profile;

  @override
  ConsumerState<_DnsSettings> createState() => _DnsSettingsState();
}

class _DnsSettingsState extends ConsumerState<_DnsSettings> {
  bool global = false;

  void _notice(String message, [VoidCallback? undo]) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: undo == null
              ? null
              : SnackBarAction(label: '撤销', onPressed: undo),
        ),
      );
  }

  Map<String, dynamic> _fields(ConfigOverrides data, String? scope) =>
      scope == null ? data.global : data.profiles[scope]?.fields ?? const {};

  Future<void> _edit(
    bool all,
    String? scope,
    Map<String, dynamic> changes, {
    bool undo = false,
  }) async {
    if (!mounted) return;
    final id = widget.profile.id;
    if (!all && scope == null) {
      try {
        scope = profileScopeKey(
          id,
          await captureProfileOwner(await appPath.homeDirPath, id),
        );
      } catch (_) {
        if (mounted) _notice('无法保存，请稍后重试');
        return;
      }
    }
    if (!mounted || ref.read(currentProfileProvider)?.id != id) return;
    if (scope != null && !scope.startsWith('$id:')) return;
    final current = ref.read(effectiveConfigProvider).value?.scopeKey;
    if (!all && current != null && current != scope) {
      _notice('订阅已更新，请重新编辑');
      return;
    }
    var next = ref.read(configOverridesProvider);
    final before = _fields(next, scope);
    for (final entry in changes.entries) {
      final key = entry.key;
      final value = entry.value;
      final updated = value == null
          ? next.clearField(key, scope: scope)
          : next.setField(key, value, scope: scope);
      if (identical(updated, next)) {
        _notice('此设置仅可用于当前订阅');
        return;
      }
      next = updated;
    }
    ref.read(configOverridesProvider.notifier).value = next;
    if (undo) return;
    final reset = changes.values.every((v) => v == null);
    _notice(
      reset
          ? '已恢复跟随'
          : all
          ? '已保存为共用设置'
          : '已保存到当前订阅',
      () {
        if (!mounted) return;
        final latest = _fields(ref.read(configOverridesProvider), scope);
        final restore = {
          for (final key in changes.keys)
            if (const DeepCollectionEquality().equals(
              latest[key],
              changes[key],
            ))
              key: before[key],
        };
        if (restore.isNotEmpty) _edit(all, scope, restore, undo: true);
      },
    );
  }

  void _system(bool value) {
    void set(bool enabled) => ref
        .read(networkSettingProvider.notifier)
        .update((old) => old.copyWith(appendSystemDns: enabled));
    set(value);
    _notice('已更新这台手机的设置', () {
      if (mounted &&
          ref.read(networkSettingProvider).appendSystemDns == value) {
        set(!value);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(configOverridesProvider);
    final actual = ref.watch(effectiveConfigProvider);
    final owner = actual.value?.scopeKey;
    if (owner != null && !owner.startsWith('${widget.profile.id}:')) {
      return const CommonScaffold(
        title: 'DNS',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final local = data.profiles[owner];
    final preview = global && local != null
        ? ref.watch(sharedEffectiveConfigProvider)
        : actual;
    final config = preview.value;
    if (actual.hasError ||
        preview.hasError ||
        config == null ||
        actual.value == null) {
      return CommonScaffold(
        title: 'DNS',
        body: Center(
          child: preview.isLoading || actual.isLoading
              ? const CircularProgressIndicator()
              : TextButton(
                  onPressed: () {
                    ref.invalidate(effectiveConfigProvider);
                    ref.invalidate(sharedEffectiveConfigProvider);
                  },
                  child: const Text('无法读取订阅，点此重试'),
                ),
        ),
      );
    }

    final all = global;
    final scope = all ? null : config.scopeKey;
    final modified =
        (all ? data.global : local?.fields ?? const <String, dynamic>{}).keys
            .where((key) => key == 'hosts' || key.startsWith('dns.'))
            .toSet();
    void save(Map<String, dynamic> values) => _edit(all, scope, values);
    void reset(Set<String> keys) => save({for (final k in keys) k: null});
    VoidCallback? follow(String key) =>
        modified.contains(key) ? () => reset({key}) : null;
    DnsEditors editors(EffectiveConfig view) => DnsEditors(
      context: context,
      config: view,
      global: all,
      modified: modified,
      save: save,
      reset: reset,
    );
    final edit = editors(config);
    final mode = config.field<String>(['dns', 'enhanced-mode']);
    final automatic = config.field<bool>(['dns', 'enable']).sourceValue != true;
    final surge = SurgeTheme.of(context);

    Widget toggle(String name, String title) {
      final field = config.field<bool>(['dns', name]);
      final key = 'dns.$name';
      return ConfigSwitchTile(
        title: title,
        value: field.configuredValue,
        source: field.source,
        subtitle: switch (name) {
          'enable' => 'dns.enable',
          'ipv6' => ['dns.ipv6', ?field.constraint].join('\n'),
          _ => name,
        },
        onChanged: (value) => save({key: value}),
        onReset: follow(key),
      );
    }

    Widget servers(String name, String title) {
      final field = config.field<List<String>>(['dns', name]);
      final key = 'dns.$name';
      final values = field.configuredValue;
      return ConfigSelectTile(
        title: title,
        value: values.isEmpty ? '未启用' : null,
        subtitle: name,
        preview: values
            .map((s) => s.contains('@') ? '•••' : s.split('?').first)
            .join(' · '),
        source: values.isEmpty && !field.overridden ? null : field.source,
        onTap: () => edit.servers(key, title),
        onReset: follow(key),
      );
    }

    Widget group(String title, List<Widget> rows, {Widget? action}) => Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            4,
            action == null ? 16 : 4,
            0,
            action == null ? 7 : 0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: context.typography.sectionTitle.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ),
              ?action,
            ],
          ),
        ),
        SurgeListSurface(
          child: Column(
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 0,
                    indent: 16,
                    thickness: surge.spacing.hairline,
                    color: surge.separator,
                  ),
                row,
              ],
            ],
          ),
        ),
      ],
    );

    return CommonScaffold(
      title: 'DNS',
      backgroundColor: surge.background,
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.code,
          tooltip: '生效 YAML',
          onPressed: editors(actual.value!).yaml,
        ),
        if (modified.isNotEmpty)
          SlAppBarIconAction(
            icon: SurgeIcons.replay,
            tooltip: '恢复跟随',
            onPressed: () => reset(modified),
          ),
      ],
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ConfigScopeBar(
            profileName: widget.profile.realLabel,
            global: all,
            onChanged: (value) => setState(() => global = value),
          ),
          if (all || automatic)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: surge.primary.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(surge.radii.card),
              ),
              child: Text(
                all
                    ? '更改将作为所有订阅的默认设置，单独改过的订阅保留自己的配置。'
                    : '当前订阅未提供 DNS，应用已自动补全可用配置。',
                style: context.typography.supporting.copyWith(
                  color: surge.textSecondary,
                ),
              ),
            ),
          group('常用设置', [
            toggle('enable', '启用 DNS'),
            ConfigSelectTile(
              title: '解析模式',
              subtitle: 'enhanced-mode',
              value: switch (mode.value) {
                'fake-ip' => 'Fake-IP',
                'redir-host' => 'Redir-Host',
                _ => mode.value,
              },
              source: mode.source,
              onTap: edit.mode,
              onReset: follow('dns.enhanced-mode'),
            ),
            if (!all && mode.value == 'fake-ip')
              ConfigSelectTile(title: 'Fake-IP 设置', onTap: edit.fakeIp),
            toggle('ipv6', 'IPv6 地址解析'),
          ]),
          group(
            'DNS 服务器',
            [
              servers('nameserver', '默认服务器'),
              servers('fallback', '备用服务器'),
              servers('default-nameserver', '引导 DNS'),
              if (!all) ConfigSelectTile(title: '更多服务器与映射', onTap: edit.more),
            ],
            action: TextButton(
              onPressed: edit.presets,
              child: const Text('套用常用预设'),
            ),
          ),
          group('解析行为', [
            toggle('respect-rules', '遵循分流规则'),
            toggle('prefer-h3', '优先使用 HTTP/3'),
            toggle('use-hosts', '使用 Hosts 映射'),
            toggle('use-system-hosts', '使用系统 Hosts'),
          ]),
          if (!all)
            group('这台手机 · 所有订阅共用', [
              ConfigSwitchTile(
                title: '追加系统 DNS',
                value: ref.watch(networkSettingProvider).appendSystemDns,
                onChanged: _system,
              ),
            ]),
        ],
      ),
    );
  }
}
