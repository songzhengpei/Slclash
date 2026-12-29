import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart' show database;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart'
    show confirmOverrideAction;
import 'package:fl_clash/views/config/yaml_studio_page.dart';
import 'package:fl_clash/views/profiles/preview.dart';
import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'custom/groups.dart';
import 'custom/rules.dart';
import 'custom/widgets.dart';
import 'renewal.dart';
import 'script.dart';
import 'standard.dart';

enum _OverwriteTab { extensions, yaml }

// The editing notifiers expose optimistic values. React only to committed
// rows, otherwise a failed write and its rollback can both reload the VPN.
final _savedGroups = StreamProvider.autoDispose.family<List<ProxyGroup>, int>(
  (_, id) => database.proxyGroupsDao.query(id).watch(),
);
final _savedRuleIds = StreamProvider.autoDispose.family<List<int>, int>(
  (_, id) => database.rulesDao
      .queryProfileCustomRules(id)
      .watch()
      .map((rules) => rules.map((rule) => rule.id).toList()),
);

@visibleForTesting
final editedProfileScopeProvider = FutureProvider.autoDispose
    .family<String?, int>((ref, id) async {
      final currentId =
          ref.watch(currentProfileIdProvider) ??
          ref.watch(currentProfileProvider)?.id;
      if (id == currentId) {
        return ref.watch(overrideScopeProvider.future);
      }
      ref.watch(
        configOverridesProvider.select((data) => data.profiles.length),
      );
      return readOverrideScope(id);
    });

class OverwriteView extends ConsumerStatefulWidget {
  final int? profileId;

  const OverwriteView({super.key, required this.profileId});

  @override
  ConsumerState<OverwriteView> createState() => _OverwriteViewState();
}

class _OverwriteViewState extends ConsumerState<OverwriteView> {
  int? _selectedProfileId;
  _OverwriteTab _tab = _OverwriteTab.extensions;
  bool _dirty = false;
  int? _dirtyProfileId;
  SettingsApply? _settingsApply;
  bool _applying = false;
  String? _scriptError;
  bool _yamlDirty = false;

  @override
  void initState() {
    super.initState();
    _selectedProfileId = widget.profileId;
  }

  @override
  void didUpdateWidget(OverwriteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileId != widget.profileId) {
      _flushDirty();
      _selectedProfileId = widget.profileId;
      _scriptError = null;
      _yamlDirty = false;
    }
  }

  @override
  void dispose() {
    _flushDirty();
    super.dispose();
  }

  int? _resolvedProfileId(List<Profile> profiles) {
    final candidate = _selectedProfileId;
    if (candidate != null &&
        (profiles.isEmpty || profiles.any((p) => p.id == candidate))) {
      return candidate;
    }
    return profiles.firstOrNull?.id ?? widget.profileId;
  }

  void _markDirty(int id) {
    if (ref.read(currentProfileIdProvider) != id) return;
    _settingsApply = ref.read(settingsApplyProvider.notifier);
    _dirtyProfileId = id;
    if (!_dirty) {
      setState(() => _dirty = true);
    }
  }

  void _flushDirty() {
    final id = _dirtyProfileId;
    final apply = _settingsApply;
    if (!_dirty || id == null || apply == null) return;
    _dirty = false;
    _dirtyProfileId = null;
    apply.savedEdit(id, () async {});
  }

  // Subscribe only while editing the active profile. The first stream
  // emission initializes the view and is never itself an edit.
  void _observeWrites(int? id) {
    if (id == null || ref.watch(currentProfileIdProvider) != id) return;
    void changed() => _markDirty(id);

    ref.listen(profilesStreamProvider, (before, after) {
      final previous = before?.asData?.value
          .where((p) => p.id == id)
          .firstOrNull;
      final next = after.asData?.value.where((p) => p.id == id).firstOrNull;
      if (previous == null || next == null || previous.url != next.url) return;
      if (previous.overwriteType != next.overwriteType ||
          previous.scriptId != next.scriptId) {
        changed();
      }
    });

    // Added rules are always stacked after any bound JS script.
    ref.listen(addedRulesStreamProvider(id), (previous, next) {
      if (previous?.asData != null &&
          next.asData != null &&
          !listEquals(previous!.requireValue, next.requireValue)) {
        changed();
      }
    });

    final mode = ref.watch(overwriteTypeProvider(id));
    if (mode == OverwriteType.custom) {
      ref.listen(_savedGroups(id), (previous, next) {
        if (previous?.asData != null &&
            next.asData != null &&
            !listEquals(previous!.requireValue, next.requireValue)) {
          changed();
        }
      });
      ref.listen(_savedRuleIds(id), (previous, next) {
        final old = previous?.asData?.value;
        final rules = next.asData?.value;
        if (old != null &&
            rules != null &&
            rules.length <= old.length &&
            !listEquals(old, rules)) {
          changed();
        }
      });
    }
  }

  Future<bool> _confirmDiscardYaml() async {
    if (!_yamlDirty) return true;
    return confirmOverrideAction(
      context,
      overwriteCopy(context, '放弃修改', 'Discard changes'),
      overwriteCopy(
        context,
        '覆写 YAML 尚未保存，要放弃这次修改吗？',
        'Discard unsaved YAML changes?',
      ),
    );
  }

  Future<void> _switchTab(_OverwriteTab next) async {
    if (next == _tab) return;
    if (_tab == _OverwriteTab.yaml && !await _confirmDiscardYaml()) return;
    if (!mounted) return;
    setState(() {
      if (_tab == _OverwriteTab.yaml) _yamlDirty = false;
      _tab = next;
    });
  }

  Future<void> _pickProfile(List<Profile> choices, int? selectedId) async {
    if (choices.length <= 1) return;
    final activeId = ref.read(currentProfileIdProvider);
    final picked = await globalState.showCommonDialog<int>(
      context: context,
      child: _ProfileSwitchDialog(
        profiles: choices,
        selectedId: selectedId,
        activeId: activeId,
      ),
    );
    if (!mounted || picked == null || picked == selectedId) return;
    if (_tab == _OverwriteTab.yaml && !await _confirmDiscardYaml()) return;
    if (!mounted) return;
    _flushDirty();
    setState(() {
      _selectedProfileId = picked;
      _scriptError = null;
      _yamlDirty = false;
    });
  }

  Future<void> _applyNow(int id) async {
    if (!_dirty || _applying || ref.read(currentProfileIdProvider) != id) {
      return;
    }
    setState(() {
      _applying = true;
      _scriptError = null;
    });
    try {
      final isRunning =
          ref.read(initProvider) &&
          ref.read(isStartProvider) &&
          !ref.read(isSmartStoppedProvider);
      if (!isRunning) {
        ref.read(settingsApplyProvider.notifier).savedEdit(id, () async {});
        if (mounted) {
          setState(() {
            _dirty = false;
            _dirtyProfileId = null;
          });
        }
        return;
      }
      final applied = await ref
          .read(setupActionProvider.notifier)
          .applyProfile(force: true);
      if (!mounted) return;
      if (applied) {
        setState(() {
          _dirty = false;
          _dirtyProfileId = null;
        });
        showSettingsMessage(
          overwriteCopy(context, '已应用到当前订阅', 'Applied to active profile'),
        );
      } else {
        setState(() {
          _scriptError = overwriteCopy(
            context,
            '应用失败，请检查脚本或规则配置',
            'Apply failed. Check script or rule settings.',
          );
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scriptError =
            formatScriptError(error) ??
            overwriteCopy(
              context,
              '应用失败，请检查脚本或规则配置',
              'Apply failed. Check script or rule settings.',
            );
      });
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profiles = ref.watch(profilesProvider);
    final id = _resolvedProfileId(profiles);
    _observeWrites(id);
    final profile = id == null ? null : ref.watch(profileProvider(id));
    final choices = profiles.isNotEmpty ? profiles : [?profile];
    final currentId = ref.watch(currentProfileIdProvider);
    final isActive = id != null && currentId == id;
    final labels = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final scopeAsync = id == null
        ? null
        : ref.watch(editedProfileScopeProvider(id));
    final scope = scopeAsync?.asData?.value;
    final scopeLoading = scopeAsync?.isLoading ?? false;
    final overrides = ref.watch(configOverridesProvider);
    final rulesOverriddenByYaml =
        scope != null && overrides.hasYamlPatchPath(scope, const ['rules']);
    final rulesOverriddenByField =
        !rulesOverriddenByYaml &&
        scope != null &&
        overrides.profiles[scope]?.fields.containsKey('rules') == true;

    final page = CommonPopScope(
      onPop: (_) => _confirmDiscardYaml(),
      child: CommonScaffold(
        backgroundColor: surge.background,
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 4,
          leading: SlAppBarIconButton(
            icon: SurgeIcons.back,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(
            settingsText(context, '订阅覆写', 'Profile overrides'),
            style: context.typography.appBarTitle,
          ),
          actions: [
            if (_dirty && isActive)
              TextButton(
                onPressed: _applying ? null : () => _applyNow(id),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: _applying
                    ? SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: surge.primary,
                        ),
                      )
                    : Text(
                        overwriteCopy(context, '立即应用', 'Apply'),
                        maxLines: 1,
                        softWrap: false,
                        style: context.typography.controlLabel.copyWith(
                          color: surge.selectionInk(surge.background),
                        ),
                      ),
              ),
            if (profile != null)
              SlAppBarIconButton(
                icon: SurgeIcons.visibility,
                tooltip: labels.preview,
                onPressed: () => BaseNavigator.push<String>(
                  context,
                  PreviewProfileView(profile: profile),
                ),
              ),
            const SizedBox(width: 6),
          ],
        ),
        body: Column(
          children: [
            _TargetProfileBar(
              profile: profile,
              isActive: isActive,
              canSwitch: choices.length > 1,
              onTap: () => _pickProfile(choices, id),
            ),
            OverwriteSectionTabs<_OverwriteTab>(
              value: _tab,
              items: [
                (_OverwriteTab.extensions, overwriteCopy(context, '扩展', 'Extensions')),
                (_OverwriteTab.yaml, overwriteCopy(context, 'YAML 对比', 'YAML diff')),
              ],
              onChanged: _switchTab,
            ),
            Expanded(
              child: _tab == _OverwriteTab.yaml
                  ? profile == null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: NullStatus(
                                emptyIcon: SurgeIcons.profileFile,
                                label: overwriteCopy(
                                  context,
                                  '请先添加或选择订阅以查看 YAML 对比',
                                  'Add or select a profile to view YAML diff',
                                ),
                              ),
                            ),
                          )
                        : scopeLoading
                        ? const Align(
                            alignment: Alignment.topCenter,
                            child: LinearProgressIndicator(),
                          )
                        : YamlStudioPage(
                            key: ValueKey((profile.id, scope)),
                            profile: profile,
                            scope: scope,
                            embedded: true,
                            requireActiveProfile: false,
                            onDirtyChanged: (dirty) {
                              if (_yamlDirty != dirty && mounted) {
                                setState(() => _yamlDirty = dirty);
                              }
                            },
                          )
                  : CustomScrollView(
                      slivers: [
                        if (profile != null &&
                            profile.overwriteType == OverwriteType.custom)
                          SliverToBoxAdapter(
                            child: _LegacyCustomNotice(profile: profile),
                          ),
                        ScriptContent(
                          profileId: id,
                          onScriptContentChanged: id == null
                              ? null
                              : () {
                                  _markDirty(id);
                                  if (mounted) {
                                    setState(() => _scriptError = null);
                                  }
                                },
                          scriptError: _scriptError,
                          onDismissError: _scriptError == null
                              ? null
                              : () => setState(() => _scriptError = null),
                        ),
                        if (rulesOverriddenByYaml || rulesOverriddenByField)
                          SliverToBoxAdapter(
                            child: _RulesOverriddenNotice(
                              fromYaml: rulesOverriddenByYaml,
                              onOpenYaml: () => _switchTab(_OverwriteTab.yaml),
                            ),
                          ),
                        StandardContent(profileId: id),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              16,
                              20,
                              24 + MediaQuery.paddingOf(context).bottom,
                            ),
                            child: Text(
                              overwriteCopy(
                                context,
                                '叠加顺序：JS 覆写脚本 → 附加分流规则（本订阅优先于全局）→ 高级 YAML 覆写',
                                'Order: JS script → Added rules (profile before global) → YAML overrides',
                              ),
                              style: context.typography.supporting.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
    return id == null ? page : ProfileIdProvider(profileId: id, child: page);
  }
}

class _TargetProfileBar extends StatelessWidget {
  const _TargetProfileBar({
    required this.profile,
    required this.isActive,
    required this.canSwitch,
    required this.onTap,
  });

  final Profile? profile;
  final bool isActive;
  final bool canSwitch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final current = profile;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          children: [
            SlIcon(
              SurgeIcons.profileFile,
              size: 18,
              color: current == null ? surge.textSecondary : surge.selectionInk(surge.card),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                current?.realLabel ??
                    overwriteCopy(
                      context,
                      '未选择订阅 · 仅管理全局规则与脚本库',
                      'No profile selected · Managing global libraries',
                    ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: current == null
                    ? type.supporting.copyWith(color: surge.textSecondary)
                    : type.controlLabel.copyWith(color: surge.textPrimary),
              ),
            ),
            if (current != null && (canSwitch || isActive)) ...[
              const SizedBox(width: 8),
              Text(
                isActive
                    ? overwriteCopy(context, '当前使用', 'Active')
                    : overwriteCopy(context, '仅编辑', 'Editing'),
                style: type.supporting.copyWith(
                  color: isActive
                      ? surge.selectionInk(surge.card)
                      : surge.textSecondary,
                ),
              ),
            ],
            if (canSwitch) ...[
              const SizedBox(width: 4),
              SlIcon(
                SurgeIcons.expand,
                size: 18,
                color: surge.textSecondary,
              ),
            ],
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: SurgeListSurface(
        child: canSwitch
            ? SurgePressable(
                onTap: onTap,
                scaleFeedback: false,
                semanticLabel: overwriteCopy(
                  context,
                  '切换编辑订阅',
                  'Switch target profile',
                ),
                child: content,
              )
            : content,
      ),
    );
  }
}

class _ProfileSwitchDialog extends StatelessWidget {
  const _ProfileSwitchDialog({
    required this.profiles,
    required this.selectedId,
    required this.activeId,
  });

  final List<Profile> profiles;
  final int? selectedId;
  final int? activeId;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: overwriteCopy(context, '选择要覆写的订阅', 'Choose profile to override'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: SingleChildScrollView(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(surge.radii.list),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < profiles.length; i++)
                  SurgeSelectableRow(
                    selected: profiles[i].id == selectedId,
                    presentation: SurgeSelectionPresentation.subtle,
                    position: i == 0
                        ? (profiles.length == 1
                              ? SurgeSelectableRowPosition.single
                              : SurgeSelectableRowPosition.first)
                        : i == profiles.length - 1
                        ? SurgeSelectableRowPosition.last
                        : SurgeSelectableRowPosition.middle,
                    radius: surge.radii.list,
                    showDivider: i != profiles.length - 1,
                    onTap: () => Navigator.of(context).pop(profiles[i].id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              profiles[i].realLabel,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.typography.itemLabel.copyWith(
                                color: surge.textPrimary,
                              ),
                            ),
                          ),
                          if (profiles[i].id == activeId) ...[
                            const SizedBox(width: 8),
                            Text(
                              overwriteCopy(context, '当前使用', 'Active'),
                              style: context.typography.supporting.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                          ],
                          if (profiles[i].id == selectedId)
                            SelectionCheck(color: surge.semantic.palette.check),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RulesOverriddenNotice extends StatelessWidget {
  const _RulesOverriddenNotice({
    required this.fromYaml,
    required this.onOpenYaml,
  });

  final bool fromYaml;
  final VoidCallback onOpenYaml;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: SurgeActionCard(
        variant: SurgeActionCardVariant.tonal,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            SlIcon(SurgeIcons.info, size: 18, color: surge.selectionInk(surge.card)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                fromYaml
                    ? overwriteCopy(
                        context,
                        '当前规则已被高级 YAML 覆写接管，这里的附加规则暂不会生效。',
                        'Rules are overridden by YAML patch. Added rules here will not apply.',
                      )
                    : overwriteCopy(
                        context,
                        '当前规则已被单订阅覆写接管，这里的附加规则暂不会生效。',
                        'Rules are overridden in this profile. Added rules here will not apply.',
                      ),
                style: context.typography.supporting.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            OverwriteTextButton(
              label: overwriteCopy(context, '查看 YAML', 'View YAML'),
              onPressed: onOpenYaml,
            ),
          ],
        ),
      ),
    );
  }
}

class _LegacyCustomNotice extends ConsumerWidget {
  const _LegacyCustomNotice({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final groupCount =
        ref.watch(proxyGroupsCountProvider(profile.id)).asData?.value ?? 0;
    final ruleCount =
        ref.watch(customRulesCountProvider(profile.id)).asData?.value ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: SurgeActionCard(
        variant: SurgeActionCardVariant.tonal,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Text(
              overwriteCopy(
                context,
                '此订阅仍在使用已下线的「自定义」模式，原有策略组和规则已保留。切换至新版叠加模式后，将启用 JS 脚本、附加规则与高级 YAML 覆写。',
                'This profile still uses the retired Custom mode. Existing groups and rules are preserved. Switch to the stackable mode to use JS script, added rules, and YAML overrides.',
              ),
              style: context.typography.supporting.copyWith(
                color: surge.textPrimary,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OverwriteTextButton(
                  label: overwriteCopy(context, '切换至新模式', 'Switch to new mode'),
                  onPressed: () {
                    ref.read(profilesProvider.notifier).updateProfile(
                      profile.id,
                      (state) => state.url == profile.url
                          ? state.copyWith(overwriteType: OverwriteType.standard)
                          : state,
                    );
                  },
                ),
                if (groupCount > 0)
                  OverwriteTextButton(
                    label: overwriteCopy(
                      context,
                      '查看旧策略组 ($groupCount)',
                      'Old groups ($groupCount)',
                    ),
                    onPressed: () => BaseNavigator.push(
                      context,
                      CustomProxyGroupsView(profile.id),
                    ),
                  ),
                if (ruleCount > 0)
                  OverwriteTextButton(
                    label: overwriteCopy(
                      context,
                      '查看旧规则 ($ruleCount)',
                      'Old rules ($ruleCount)',
                    ),
                    onPressed: () => BaseNavigator.push(
                      context,
                      CustomRulesView(profile.id),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
