import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/state.dart';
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
    return _DnsSettings(profile, key: ValueKey(profile.id));
  }
}

class _DnsSettings extends ConsumerStatefulWidget {
  const _DnsSettings(this.profile, {super.key});
  final Profile profile;

  @override
  ConsumerState<_DnsSettings> createState() => _DnsSettingsState();
}

class _DnsSettingsState extends ConsumerState<_DnsSettings> {
  bool global = false;

  Future<void> _edit(
    bool all,
    String? scope,
    Map<String, dynamic> changes,
  ) async {
    if (!mounted) return;
    final id = widget.profile.id;
    EffectiveConfig? inherited;
    if (!all) {
      try {
        if (changes.values.any((v) => v != null)) {
          // Without local edits the actual preview already is the inherited one.
          final hasLocal = ref
              .read(configOverridesProvider)
              .profiles
              .containsKey(scope);
          inherited = await ref.read(
            (hasLocal ? sharedEffectiveConfigProvider : effectiveConfigProvider)
                .future,
          );
          if (!mounted) return;
          if (inherited == null || inherited.scopeKey != scope) {
            globalState.showNotifier('订阅已更新，请重新编辑');
            return;
          }
        }
        scope ??= profileScopeKey(
          id,
          await captureProfileOwner(await appPath.homeDirPath, id),
        );
      } catch (_) {
        if (mounted) globalState.showNotifier('无法保存，请稍后重试');
        return;
      }
    }
    if (!mounted || ref.read(currentProfileProvider)?.id != id) return;
    if (scope != null && !scope.startsWith('$id:')) return;
    final current = ref.read(effectiveConfigProvider).value?.scopeKey;
    if (!all && current != null && current != scope) {
      globalState.showNotifier('订阅已更新，请重新编辑');
      return;
    }
    var next = ref.read(configOverridesProvider);
    for (final entry in changes.entries) {
      final key = entry.key;
      final value = entry.value;
      final path = key.split('.');
      final original = switch (value) {
        List() => inherited?.field<List<String>>(path).configuredValue,
        Map() => inherited?.field<Map<String, dynamic>>(path).configuredValue,
        _ => inherited?.field<dynamic>(path).configuredValue,
      };
      final clear =
          value == null ||
          (!all && const DeepCollectionEquality().equals(original, value));
      final updated = clear
          ? next.clearField(key, scope: scope)
          : next.setField(key, value, scope: scope);
      if (identical(updated, next)) {
        globalState.showNotifier('请检查共用设置的格式，地址不能包含账号或密钥');
        return;
      }
      next = updated;
    }
    ref.read(configOverridesProvider.notifier).value = next;
  }

  Future<void> _confirmReset(bool all, VoidCallback reset) async {
    final label = all ? '清空覆写' : '恢复原值';
    final accepted = await globalState.showCommonDialog<bool>(
      context: context,
      child: Builder(
        builder: (dialog) => CommonDialog(
          title: label,
          renewal: useR50,
          actions: [
            SizedBox(
              width: 300,
              child: SurgeDialogActionRow(
                cancelLabel: '取消',
                submitLabel: label,
                onCancel: () => Navigator.pop(dialog),
                onSubmit: () => Navigator.pop(dialog, true),
              ),
            ),
          ],
          child: Text(
            all
                ? '将清空所有订阅共用的 DNS 覆写，保留各订阅单独的修改？'
                : '将清除当前订阅的 DNS 修改，恢复为订阅原有配置？',
          ),
        ),
      ),
    );
    if (mounted && accepted == true) reset();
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
    final shared = local == null
        ? actual
        : ref.watch(sharedEffectiveConfigProvider);
    final preview = global ? shared : actual;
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
    final fakeKeys = {'dns.fake-ip-range', 'dns.fake-ip-filter'};
    final fakeEdits = modified.intersection(fakeKeys);
    final fakeSource = fakeKeys
        .map((key) => config.field(key.split('.')).source)
        .where(
          (source) =>
              source == FieldSource.profileOverride ||
              source == FieldSource.globalOverride,
        )
        .toSet();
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

    Widget mapping(String key, String title) {
      final field = config.field<Map<String, dynamic>>(key.split('.'));
      return ConfigSelectTile(
        title: title,
        subtitle: key.split('.').last,
        value: field.value.isEmpty ? '未设置' : '${field.value.length} 条',
        source: field.source,
        onTap: () => edit.mapping(key, title),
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
      appBar: AppBar(
        title: Text('DNS', style: context.typography.appBarTitle),
        centerTitle: false,
        leading: SlAppBarIconButton(
          icon: SurgeIcons.back,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        actions: [
          TextButton(
            onPressed: editors(actual.value!).yaml,
            child: const Text('YAML'),
          ),
          if (modified.isNotEmpty)
            TextButton(
              onPressed: () => _confirmReset(all, () => reset(modified)),
              child: Text(all ? '清空覆写' : '恢复原值'),
            ),
          const SizedBox(width: 6),
        ],
      ),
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
            if (mode.value == 'fake-ip')
              ConfigSelectTile(
                title: 'Fake-IP 设置',
                subtitle: 'fake-ip-range / fake-ip-filter',
                source: fakeSource.contains(FieldSource.profileOverride)
                    ? FieldSource.profileOverride
                    : fakeSource.firstOrNull,
                onTap: edit.fakeIp,
                onReset: fakeEdits.isEmpty ? null : () => reset(fakeEdits),
              ),
            toggle('ipv6', 'IPv6 解析'),
          ]),
          group(
            'DNS 服务器与映射',
            [
              servers('nameserver', '默认 DNS'),
              servers('fallback', '备用 DNS'),
              servers('default-nameserver', '基础 DNS'),
              servers('proxy-server-nameserver', '节点域名 DNS'),
              mapping('dns.nameserver-policy', '域名解析策略'),
              mapping('hosts', '自定义 Hosts'),
            ],
            action: TextButton(
              onPressed: edit.presets,
              child: const Text('套用常用预设'),
            ),
          ),
          group('解析行为', [
            toggle('respect-rules', '遵循分流规则'),
            toggle('prefer-h3', '优先 HTTP/3'),
            toggle('use-hosts', '启用自定义 Hosts'),
            toggle('use-system-hosts', '启用系统 Hosts'),
            if (all)
              ConfigSwitchTile(
                title: '追加系统 DNS',
                subtitle: 'append-system-dns',
                value: ref.watch(networkSettingProvider).appendSystemDns,
                onChanged: (enabled) => ref
                    .read(networkSettingProvider.notifier)
                    .update((old) => old.copyWith(appendSystemDns: enabled)),
              ),
          ]),
        ],
      ),
    );
  }
}
