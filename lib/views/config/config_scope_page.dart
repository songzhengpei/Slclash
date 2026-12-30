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
import 'config_hierarchy.dart';
import 'config_override_actions.dart';

export 'config_hierarchy.dart' show ConfigSection;

class ConfigScope {
  const ConfigScope(
    this.config,
    this.effective,
    this.all,
    this.modified,
    this.save, {
    required this.hasProfile,
    this.readOnly = false,
    this.profileLabel,
    this.onToggleEdit,
    this.onReadOnlyTap,
    this.isZh = true,
    ConfigScope? shared,
  }) : _shared = shared;

  final EffectiveConfig config, effective;
  final bool all, hasProfile, readOnly, isZh;
  final Set<String> modified;
  final ValueChanged<Map<String, dynamic>> save;
  final String? profileLabel;
  final ValueChanged<bool>? onToggleEdit;
  final VoidCallback? onReadOnlyTap;
  final ConfigScope? _shared;
  ConfigScope get shared => _shared ?? this;

  T display<T>(EffectiveField<T> field) => readOnly
      ? field.sourceValue ?? field.configuredValue
      : field.configuredValue;

  String get resetLabel => isZh
      ? (all ? '清除覆写' : '恢复订阅默认')
      : (all ? 'Clear override' : 'Reset to profile default');

  String resetLabelFor(BuildContext context) => all
      ? settingsText(context, '清除覆写', 'Clear override')
      : settingsText(context, '恢复订阅默认', 'Reset to profile default');
  VoidCallback? reset(String key) =>
      !readOnly && modified.contains(key) ? () => save({key: null}) : null;

  /// Picks the active scope for a whitelisted global key without moving rows
  /// between groups. Existing legacy profile overrides stay editable in place.
  ConfigScope globalFieldScope(String key) =>
      !all && modified.contains(key) ? this : shared;

  String profileScopeCaption(BuildContext context) {
    final name = profileLabel?.trim() ?? '';
    return name.isEmpty
        ? settingsText(context, '仅当前订阅', 'Current profile only')
        : settingsText(context, '仅当前订阅 · $name', 'Current profile · $name');
  }

  /// Section header for profile-scoped overrides: displays static scope text
  /// and an inline edit toggle instead of locking controls from another group.
  Widget profileSection(
    BuildContext context, {
    required String title,
    required List<Widget> rows,
    bool alwaysEditable = false,
  }) {
    return ConfigSection(
      title,
      rows,
      subtitle: hasProfile ? profileScopeCaption(context) : null,
      trailing: hasProfile && !alwaysEditable && onToggleEdit != null
          ? ProfileEditToggle(editing: !readOnly, onChanged: onToggleEdit!)
          : null,
    );
  }
}

class ConfigScopePage extends ConsumerStatefulWidget {
  const ConfigScopePage({
    super.key,
    required this.title,
    required this.keys,
    required this.builder,
    this.yaml,
    this.profileAlwaysEditable = false,
  });

  final String title;
  final Set<String> keys;
  final bool profileAlwaysEditable;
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
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    String t(String zh, String en) => isZh ? zh : en;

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
        showSettingsMessage(
          t('订阅或设置已更新，请重新编辑', 'Profile or settings changed. Please edit again.'),
        );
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

    void notifyReadOnly() {
      showSettingsMessage(
        t(
          '当前为只读预览，请在分组标题栏开启「编辑」',
          'Read-only preview. Turn on Edit in this section header first.',
        ),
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
        '将清除当前订阅本页的 ${modified.length} 项修改，恢复订阅默认。全局与本机设置保留。',
        'Remove ${modified.length} changes for this profile on this page? Global and device settings are kept.',
      );
      _closing = true;
      try {
        final accepted = await globalState.showCommonDialog<bool>(
          context: context,
          child: Builder(
            builder: (dialog) => CommonDialog(
              title: t(
                '关闭${widget.title}编辑？',
                'Disable ${widget.title} overrides?',
              ),
              actions: configDialogActions(
                dialog,
                confirm: t('恢复默认', 'Restore defaults'),
                onSave: () => Navigator.pop(dialog, true),
              ),
              child: Text(
                [
                  message,
                  if (names.isNotEmpty) 'YAML · ${names.join(t('、', ', '))}',
                ].join('\n'),
              ),
            ),
          ),
        );
        if (accepted != true || !mounted) return;
        if (!current() ||
            await ref.refresh(overrideScopeProvider.future) != owner ||
            !current()) {
          if (mounted) {
            showSettingsMessage(
              t(
                '订阅或设置已更新，请重新编辑',
                'Profile or settings changed. Please edit again.',
              ),
            );
          }
          return;
        }
        final next = plan.build();
        ref.read(configOverridesProvider.notifier).value = next;
        setState(() => _unlocked.remove(identity));
      } catch (_) {
        if (mounted) {
          showSettingsMessage(
            t(
              '无法安全清除，请检查订阅与高级覆写 YAML',
              'Could not reset safely. Check the profile and YAML patch.',
            ),
          );
        }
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
        profileLabel: profile?.label,
        isZh: isZh,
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
        profileLabel: profile?.label,
        onToggleEdit: id == null || widget.profileAlwaysEditable ? null : toggle,
        onReadOnlyTap: id == null || unlocked ? null : notifyReadOnly,
        isZh: isZh,
      );
      return widget.builder(context, local);
    }

    final displayed = ready
        ? (effective, inherited)
        : keepRows
        ? (retained.actual, retained.inherited)
        : null;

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
            SlAppBarIconButton(
              icon: SurgeIcons.yamlSource,
              tooltip: t('查看生效 YAML', 'View effective YAML'),
              onPressed: ready
                  ? () => globalState.showCommonDialog<void>(
                      context: context,
                      child: ConfigYamlDialog(
                        yaml: widget.yaml!(effective, false),
                      ),
                    )
                  : null,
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
          if (displayed != null)
            for (final row in sections(displayed.$1, displayed.$2))
              IgnorePointer(ignoring: !ready, child: row),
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
