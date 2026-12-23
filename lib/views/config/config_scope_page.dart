import 'package:fl_clash/providers/override_scope.dart';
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

class ConfigScope {
  const ConfigScope(
    this.config,
    this.effective,
    this.all,
    this.modified,
    this.save, {
    required this.hasProfile,
    this.readOnly = false,
    ConfigScope? shared,
  }) : _shared = shared;

  final EffectiveConfig config, effective;
  final bool all, hasProfile, readOnly;
  final Set<String> modified;
  final ValueChanged<Map<String, dynamic>> save;
  final ConfigScope? _shared;
  ConfigScope get shared => _shared ?? this;
  ConfigScope common(String key) =>
      all || modified.contains(key) ? this : shared;
  T display<T>(EffectiveField<T> field) => readOnly
      ? field.sourceValue ?? field.configuredValue
      : field.configuredValue;

  String get resetLabel => all ? '清除覆写' : '恢复原值';
  VoidCallback? reset(String key) =>
      !readOnly && modified.contains(key) ? () => save({key: null}) : null;
}

class ConfigScopePage extends ConsumerStatefulWidget {
  const ConfigScopePage({
    super.key,
    required this.title,
    required this.keys,
    required this.builder,
    this.yaml,
    this.showShared = true,
    this.sharedOnly = false,
    this.profileAlwaysEditable = false,
  });

  final String title;
  final Set<String> keys;
  final bool showShared, sharedOnly, profileAlwaysEditable;
  final List<Widget> Function(BuildContext context, ConfigScope data) builder;
  final String Function(EffectiveConfig effective, bool all)? yaml;

  @override
  ConsumerState<ConfigScopePage> createState() => _ConfigScopePageState();
}

class _ConfigScopePageState extends ConsumerState<ConfigScopePage> {
  // A page-local unlock is deliberately not a configuration change.
  final _unlocked = <(int, String?)>{};
  bool _closing = false;

  // Keep the mounted list (and its scroll offset) while the two asynchronous
  // previews settle. Never reuse a snapshot across profile lifetimes.
  ({int id, String url, EffectiveConfig actual, EffectiveConfig inherited})?
  _last;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final id = profile?.id;
    final edits = ref.watch(configOverridesProvider);
    final actual = profile == null ? null : ref.watch(effectiveConfigProvider);
    final latest = profile == null
        ? synthesizeEffectiveConfig(source: const {}, overrides: edits)
        : actual?.value;
    final previous = _last;
    if (previous != null &&
        (id != previous.id ||
            profile?.url != previous.url ||
            (latest != null && latest.scopeKey != previous.actual.scopeKey))) {
      _last = null;
    }
    final effective =
        latest ?? (actual?.isLoading == true ? _last?.actual : null);
    final owner = effective?.scopeKey;
    final shared = edits.profiles[owner] == null
        ? null
        : ref.watch(sharedEffectiveConfigProvider);
    final inherited = shared == null
        ? effective
        : shared.value?.scopeKey == owner && shared.value != null
        ? shared.value
        : shared.isLoading
        ? _last?.inherited
        : null;
    final ready =
        effective != null &&
        inherited != null &&
        actual?.hasError != true &&
        shared?.hasError != true &&
        inherited.scopeKey == owner &&
        (owner == null || owner.startsWith('$id:'));
    if (ready &&
        id != null &&
        actual?.isLoading != true &&
        shared?.isLoading != true) {
      _last = (
        id: id,
        url: profile!.url,
        actual: effective,
        inherited: inherited,
      );
    }
    // A transient null/error during an apply must not replace the entire
    // route. Keep the previous same-source rows inert until recovery.
    final retained = _last;
    final refreshing = actual?.isLoading == true || shared?.isLoading == true;
    final keepRows =
        !ready &&
        retained != null &&
        (shared?.value == null ||
            shared?.value?.scopeKey == retained.actual.scopeKey);
    final modified = modifiedConfigKeys(edits, false, owner, widget.keys);
    final unlocked =
        id != null &&
        (widget.profileAlwaysEditable ||
            modified.isNotEmpty ||
            _unlocked.contains((id, owner)));
    final surge = SurgeTheme.of(context);
    String t(String zh, String en) => settingsText(context, zh, en);
    final sharedTitle = t('共用覆写', 'Shared overrides');

    bool current() {
      if (!ready ||
          !mounted ||
          ref.read(currentProfileProvider)?.id != id ||
          !identical(ref.read(configOverridesProvider), edits)) {
        return false;
      }
      if (id == null) return true;
      final latest = ref.read(effectiveConfigProvider);
      return !latest.isLoading &&
          !latest.hasError &&
          identical(latest.value, effective) &&
          latest.value?.scopeKey == owner;
    }

    void save(bool all, Map<String, dynamic> changes) {
      if (!mounted ||
          changes.isEmpty ||
          !widget.keys.containsAll(changes.keys)) {
        return;
      }
      if (!current()) {
        showSettingsMessage('订阅或设置已更新，请重新编辑');
        return;
      }
      if (!all &&
          !widget.profileAlwaysEditable &&
          (!unlocked ||
              _closing ||
              (modified.isEmpty && !_unlocked.contains((id, owner))))) {
        return;
      }
      editConfigOverrides(
        ref,
        id,
        all,
        all ? null : owner,
        changes,
        shared: inherited,
      );
    }

    Future<void> toggle(bool enable) async {
      if (id == null || _closing || !current()) return;
      final identity = (id, owner);
      if (enable || modified.isEmpty) {
        setState(
          () => enable ? _unlocked.add(identity) : _unlocked.remove(identity),
        );
        return;
      }
      if (owner == null) return;
      final plan = PageOverrideReset(edits, owner, widget.keys);
      final names = plan.yamlKeys.toList()..sort();
      final message = t(
        '将清除当前订阅本页的 ${modified.length} 项修改，恢复继承。共用与本机设置保留。',
        'Remove ${modified.length} changes for this profile on this page? Shared and device settings are kept.',
      );
      _closing = true;
      try {
        final accepted = await globalState.showCommonDialog<bool>(
          context: context,
          child: Builder(
            builder: (dialog) => CommonDialog(
              title: t(
                '关闭${widget.title}覆写？',
                'Disable ${widget.title} overrides?',
              ),
              actions: configDialogActions(
                dialog,
                confirm: t('关闭覆写', 'Disable'),
                onSave: () => Navigator.pop(dialog, true),
              ),
              child: Text(
                [
                  message,
                  if (names.isNotEmpty) 'YAML · ${names.join('、')}',
                ].join('\n'),
              ),
            ),
          ),
        );
        if (accepted != true || !mounted) return;
        if (!current() ||
            await ref.refresh(overrideScopeProvider.future) != owner ||
            !current()) {
          if (mounted) showSettingsMessage('订阅或设置已更新，请重新编辑');
          return;
        }
        final next = plan.build();
        ref.read(configOverridesProvider.notifier).value = next;
        setState(() => _unlocked.remove(identity));
      } catch (_) {
        if (mounted) showSettingsMessage('无法安全清除，请检查订阅与高级覆写 YAML');
      } finally {
        _closing = false;
      }
    }

    List<Widget> sections(
      EffectiveConfig effective,
      EffectiveConfig inherited,
    ) {
      final global = ConfigScope(
        inherited,
        effective,
        true,
        modifiedConfigKeys(edits, true, owner, widget.keys),
        (changes) => save(true, changes),
        hasProfile: id != null,
      );
      final local = ConfigScope(
        effective,
        effective,
        false,
        modified,
        (changes) => save(false, changes),
        shared: global,
        hasProfile: id != null,
        readOnly: !unlocked,
      );
      final content = widget.builder(
        context,
        widget.sharedOnly ? global : local,
      );
      if (id == null || widget.sharedOnly || widget.profileAlwaysEditable) {
        return content;
      }
      final first = content.firstOrNull;
      final general = first is ConfigSection && first.general ? first : null;
      return [
        ConfigSection.general(general?.title ?? t('通用设置', 'General settings'), [
          ConfigSwitchTile(
            title: t('开启订阅覆写', 'Enable profile overrides'),
            value: unlocked,
            onChanged: toggle,
          ),
          ...?general?.rows,
        ]),
        ...content.skip(general == null ? 0 : 1),
      ];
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
          child: Text(
            widget.sharedOnly ? sharedTitle : widget.title,
            style: context.typography.appBarTitle,
          ),
        ),
        actions: [
          if (widget.yaml != null && profile != null && !widget.sharedOnly)
            TextButton(
              onPressed: ready
                  ? () => globalState.showCommonDialog<void>(
                      context: context,
                      child: ConfigYamlDialog(
                        yaml: widget.yaml!(effective, false),
                      ),
                    )
                  : null,
              child: const SizedBox(
                width: 44,
                child: FittedBox(fit: BoxFit.scaleDown, child: Text('YAML')),
              ),
            ),
          if (widget.showShared && !widget.sharedOnly)
            TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => ConfigScopePage(
                    title: widget.title,
                    keys: widget.keys,
                    builder: widget.builder,
                    sharedOnly: true,
                  ),
                ),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 88),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(sharedTitle),
                ),
              ),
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
          if (ready)
            for (final row in sections(effective, inherited))
              IgnorePointer(ignoring: false, child: row)
          else if (keepRows)
            for (final row in sections(retained.actual, retained.inherited))
              IgnorePointer(child: row),
          if (!ready && refreshing && !keepRows)
            const LinearProgressIndicator(),
          if (!ready && !refreshing)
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
  const ConfigSection(this.title, this.rows, {super.key}) : general = false;
  const ConfigSection.general(this.title, this.rows, {super.key})
    : general = true;
  final bool general;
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
          child: Text(
            title,
            style: context.typography.sectionTitle.copyWith(
              color: surge.textSecondary,
            ),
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
  }
}
