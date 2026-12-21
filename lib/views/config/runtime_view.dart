import 'dart:async';
import 'dart:convert';
import 'package:fl_clash/services/mihomo_config/runtime_origin.dart';
import 'package:fl_clash/services/mihomo_config/runtime_defaults.dart';
import 'package:fl_clash/widgets/sl_icon.dart';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/mihomo_config/source_config.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tools.dart' show DeviceNetworkPage, DnsSettingsPage;
import 'general.dart' show TestUrlItem, AppendSystemDNSItem;
import 'listener_risk.dart';
import 'runtime_trial.dart';
import 'network_evidence.dart';
import 'runtime_field_spec.dart';
import 'runtime_outbound.dart';
import 'runtime_task_row.dart';

part 'runtime_sections.dart';
part 'runtime_fields.dart';
part 'runtime_controls.dart';
part 'runtime_tasks.dart';
part 'runtime_protocol_editor.dart';
part 'runtime_rule_editor.dart';

const runtimeFieldNames = _names;
const runtimeFieldEnglishNames = _englishNames;

enum RuntimeFilter { all, supplied, additions, overrides, differences }

class RuntimeView extends ConsumerStatefulWidget {
  const RuntimeView({
    super.key,
    this.preview,
    this.section,
    this.initialFilter = RuntimeFilter.all,
    this.initialFields = false,
    this.initialQuery = '',
  });
  final RuntimeSection? section;
  final RuntimeFilter initialFilter;
  final bool initialFields;
  final String initialQuery;
  final RuntimeInspection? preview;
  @override
  ConsumerState<RuntimeView> createState() => _RuntimeViewState();
}

class _RuntimeViewState extends ConsumerState<RuntimeView>
    with WidgetsBindingObserver {
  RuntimeInspection? snapshot;
  RuntimeDraft get draft => snapshot!.draft;
  bool busy = false, failed = false, dirty = false, stale = false;
  int generation = 0;
  bool _foreground = true;
  Timer? _expiry;
  void _armExpiry() {
    _expiry?.cancel();
    if (!_foreground || snapshot?.sampledAt == null || readback.isEmpty) return;
    _expiry = Timer(const Duration(seconds: 30), () async {
      if (!mounted || !_foreground || stale) return;
      final previous = snapshot!;
      final ticket = generation;
      // Never re-materialize, start the core or rerun a script on a timer.
      // Expire the old sample first, including open details and draft inputs.
      setState(_expireEvidence);
      if (widget.preview != null ||
          busy ||
          previous.confirmed == null ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final (status, data) = await readRuntimeEvidence(previous.confirmed);
      if (!mounted ||
          !_foreground ||
          busy ||
          ticket != generation ||
          previous != snapshot ||
          previous.confirmed != settingsRuntimeRecord.value) {
        return;
      }
      setState(() {
        stale = false;
        snapshot = RuntimeInspection(
          draft,
          confirmed: previous.confirmed,
          profileName: previous.profileName,
          status: status,
          readback: data,
          sampledAt: status == InspectionStatus.received
              ? DateTime.now()
              : null,
        );
        _evidenceRevision.value++;
      });
      _armExpiry();
    });
  }

  final _evidenceRevision = ValueNotifier<int>(0);
  void _expireEvidence() {
    _expiry?.cancel();
    stale = true;
    _evidenceRevision.value++;
  }

  RuntimeProjection? _projection;
  RuntimeProjection get projection => _projection ??= RuntimeProjection(
    draft,
    confirmed: snapshot!.confirmed?.document,
  );
  bool refreshPending = false;
  final suspended = <String, RuntimeDraft>{};
  List<String> path = [];
  late RuntimeFilter filter;
  bool fieldsOpen = false;
  RuntimeFilter get _initialFilter => widget.section == RuntimeSection.edits
      ? RuntimeFilter.overrides
      : widget.initialFilter;
  bool get _returnToOverview =>
      fieldsOpen && !widget.initialFields && snapshot != null;
  bool get _home =>
      path.isEmpty &&
      query.isEmpty &&
      filter == RuntimeFilter.all &&
      !fieldsOpen;
  String query = '';
  final search = TextEditingController();
  final scroll = ScrollController();
  String t(String zh, String en) => settingsText(context, zh, en);
  SurgeTheme get colors => SurgeTheme.of(context);
  Document get readback =>
      snapshot?.draft.global == true ||
          stale ||
          {
            InspectionStatus.failed,
            InspectionStatus.stale,
            InspectionStatus.stopped,
          }.contains(snapshot!.status)
      ? const {}
      : snapshot!.readback;

  @override
  void initState() {
    super.initState();
    filter = _initialFilter;
    fieldsOpen = widget.initialFields;
    search.text = widget.initialQuery;
    query = search.text.toLowerCase().trim();
    snapshot = widget.preview;
    dirty = snapshot?.draft.dirty ?? false;
    WidgetsBinding.instance.addObserver(this);
    _armExpiry();
    if (snapshot == null) {
      settingsRuntimeRecord.addListener(_changed);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    generation++;
    _expiry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    settingsRuntimeRecord.removeListener(_changed);
    _evidenceRevision.dispose();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _changed();
    } else if (mounted) {
      setState(_expireEvidence);
    }
  }

  void _changed() {
    if (!mounted || !_foreground) return;
    if (busy) {
      refreshPending = true;
      return;
    }
    if (dirty || ModalRoute.of(context)?.isCurrent == false) {
      generation++;
      setState(_expireEvidence);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.preview != null) return;
    final request = ++generation;
    refreshPending = false;
    final previousScope = snapshot?.draft.document.input.scope;
    final global = snapshot?.draft.global == true;
    setState(() {
      busy = true;
      failed = false;
      _expireEvidence();
    });
    try {
      final data = await inspectRuntime(ref);
      if (!mounted || generation != request) return;
      setState(() {
        final restored = suspended.remove(data.draft.document.input.scope);
        if (global &&
            previousScope == data.draft.document.input.scope &&
            restored == null) {
          data.draft.switchScope(true);
        }
        snapshot = restored == null
            ? data
            : RuntimeInspection(
                restored,
                profileName: data.profileName,
                status: InspectionStatus.stale,
              );
        _projection = null;
        stale = restored != null || !_foreground || refreshPending;
        dirty = restored != null;
      });
      _armExpiry();
      final target = valueAt(draft.values, path);
      if (previousScope != null &&
              previousScope != data.draft.document.input.scope ||
          (target is! Map && target is! List)) {
        _open([]);
      }
    } catch (_) {
      if (mounted && generation == request) {
        setState(() {
          failed = true;
          snapshot = null;
        });
      }
    } finally {
      if (mounted && generation == request) {
        setState(() => busy = false);
        if (refreshPending) _changed();
      }
    }
  }

  void _open(List<String> next) {
    if (scroll.hasClients) scroll.jumpTo(0);
    search.clear();
    setState(() {
      path = next;
      query = '';
    });
  }

  void _update(VoidCallback action) {
    setState(() {
      action();
      _projection = null;
      dirty = draft.dirty;
    });
  }

  Future<bool> _confirm(String title, String detail, String action) async {
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(detail)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(t('取消', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _discard() async =>
      !dirty ||
      await _confirm(
        t('放弃未保存的修改？', 'Discard changes?'),
        t('已经保存的设置不变。', 'Saved overrides will be kept.'),
        t('放弃', 'Discard'),
      );
  Future<void> _back() async {
    if (busy) return;
    if (path.isNotEmpty) {
      final direct =
          !fieldsOpen &&
          path.length == 2 &&
          ((widget.section == RuntimeSection.dns && path.first == 'dns') ||
              (widget.section == RuntimeSection.groups &&
                  path.first == 'proxy-groups'));
      _open(direct ? [] : path.sublist(0, path.length - 1));
      return;
    }
    if (_returnToOverview) {
      setState(() {
        fieldsOpen = false;
        filter = _initialFilter;
      });
      _open([]);
      return;
    }
    if (suspended.isNotEmpty &&
        !await _confirm(
          t('放弃其他订阅未保存的修改？', 'Discard other drafts?'),
          t(
            '离开此页后，其他订阅未保存的修改也会丢失。',
            'Drafts for other profiles are kept on this page only.',
          ),
          t('放弃', 'Discard'),
        )) {
      return;
    }
    if (await _discard() && mounted) Navigator.of(context).pop();
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _reviewConflicts() async {
    final selected = draft;
    final scope = selected.scope;
    final issues = <String>{};
    overlayEdits(
      selected.inherited,
      selected.pending,
      conflicts: issues,
      global: selected.global,
      ownerScope: selected.document.input.scope,
    );
    if (issues.isEmpty) {
      _message(
        t(
          '这里没有需要处理的修改。请检查其他订阅或所有订阅。',
          'No pending conflicts here. Check the other scope or save the draft.',
        ),
      );
      return;
    }
    final key = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('待核对的覆写', 'Review skipped edits')),
        children: [
          for (final item in issues)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, item),
              child: Text(_displayPath(pathOf(item)).join(' · ')),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c),
            child: Text(t('稍后处理', 'Review later')),
          ),
        ],
      ),
    );
    if (key == null || !_current(selected, scope)) return;
    final p = pathOf(key);
    final whole = p.length == 1 && namedCollections.contains(p.first);
    if (await _confirm(
          whole
              ? t('恢复此列表的所有覆写？', 'Reset all edits in this list?')
              : t('恢复此项跟随？', 'Inherit this field?'),
          whole
              ? t(
                  '对象已无法唯一匹配。恢复会清除此范围整张列表的修改。可取消并保留原稿。',
                  'The object cannot be identified. This clears all edits to the list in this scope. Cancel to keep them.',
                )
              : t(
                  '来源、协议或上游内容已变化，或此项只允许在本订阅设置。此操作只确认修改，之后可重新编辑。',
                  'The source, protocol or upstream changed, or this field requires a local edit. Reset in the draft, then edit again.',
                ),
          t('确认修改', 'Update draft'),
        ) &&
        _current(selected, scope)) {
      _update(() => selected.reset(p));
    }
  }

  Future<void> _save() async {
    if (busy) return;
    final origin = draft;
    final scope = origin.scope;
    final diff = draft.changes;
    final lines = <String>[];
    for (final change in diff) {
      final p = change.path;
      final from = valueAt(draft.initial, p);
      final after = change.value;
      if (from is List && after is List) {
        if (p.length == 1 && namedCollections.contains(p.first)) {
          final rows = describeNamedChanges(
            from,
            after,
            field: (i, path) =>
                _displayPath([...p, '$i', ...path]).skip(2).join('.'),
            t: t,
          );
          if (rows != null) {
            lines.add([p.first, ...rows].join('\n'));
            continue;
          }
        }
        final affected = <String>[];
        for (int i = 0; i < from.length || i < after.length; i++) {
          if (i >= from.length || i >= after.length) {
            affected.add('#${i + 1} ${i >= from.length ? '+' : '−'}');
            continue;
          }
          final old = from[i], next = after[i];
          if (deepConfigEquals(old, next)) continue;
          final fields = old is Map && next is Map
              ? diffStructuralChanges(Document.from(old), Document.from(next))
                    .map(
                      (item) => _displayPath([
                        ...p,
                        '$i',
                        ...item.path,
                      ]).skip(p.length + 1).join('.'),
                    )
                    .join(', ')
              : '${_summary(p, old)} → ${_summary(p, next)}';
          affected.add('#${i + 1} $fields');
        }
        lines.add([_displayPath(p).join('.'), ...affected].join('\n'));
        continue;
      }
      lines.add(
        '${_displayPath(p).join('.')}\n${_summary(p, from)} → ${change.type == StructuralChangeType.remove ? t('移除', 'Remove') : _summary(p, change.value)}',
      );
    }
    if (draft.resetAll) {
      lines.add(t('移除这个范围内的修改，恢复跟随', 'Clear overrides at this scope'));
    } else {
      for (final key in draft.resetKeys) {
        final p = pathOf(key);
        if (draft.isPinned(p)) continue;
        final mapped = correspondingPath(draft.values, draft.inherited, p);
        if (mapped != null &&
            !deepConfigEquals(
              valueAt(draft.values, p),
              valueAt(draft.inherited, mapped),
            )) {
          continue;
        }
        final field = _displayPath(p).join('.');
        lines.add(t('恢复跟随 · $field', 'Inherit · $field'));
      }
    }
    for (final key in draft.pinned) {
      final p = pathOf(key);
      final field = _displayPath(p).join('.');
      final value = _detailValue(p, draft.values);
      lines.add(t('固定当前值 · $field · $value', 'Pin value · $field · $value'));
    }
    if (projection.changed(dnsIpv6Path)) {
      final from = _summary(
        dnsIpv6Path,
        valueAt(projection.saved, dnsIpv6Path),
      );
      final after = _summary(
        dnsIpv6Path,
        valueAt(projection.proposed, dnsIpv6Path),
      );
      lines.add(t('DNS IPv6  $from → $after', 'DNS IPv6  $from → $after'));
    }
    if (projection.nextDns?.constrained == true) {
      lines.add(
        t(
          '网络设置中的 IPv6 已关闭，DNS 暂时无法使用 IPv6。',
          'Core IPv6 is off. DNS IPv6 will remain off.',
        ),
      );
    }

    if (lines.isEmpty) {
      lines.add(
        t('移除选中的修改，恢复跟随', 'Clear selected overrides and inherit again'),
      );
    }
    if (widget.preview != null) {
      await _confirm(
        t('确认修改', 'Review changes'),
        lines.join('\n\n'),
        t('返回草稿', 'Back to draft'),
      );
      return;
    }
    if (!_current(origin, scope)) return;
    setState(() => busy = true);
    try {
      final saved = await reviewRuntimeDraft(ref, origin, changes: lines);
      if (!mounted || !identical(snapshot?.draft, origin)) return;
      if (saved) await _load();
    } finally {
      if (mounted && identical(snapshot?.draft, origin)) {
        setState(() {
          busy = false;
          if (refreshPending) stale = true;
        });
      }
    }
  }

  bool _current(RuntimeDraft origin, String scope) {
    if (!mounted) return false;
    if (!identical(snapshot?.draft, origin) || scope != origin.scope) {
      _message(t('配置已变化，请重新打开', 'Configuration changed. Reopen this field.'));
      return false;
    }
    return true;
  }

  Future<void> _yaml({Document? readOnly, String? title}) async {
    final origin = draft;
    final scope = origin.scope;
    if (!await _confirm(
          t('可能包含敏感信息', 'Sensitive content'),
          t(
            '仅在私密环境查看。请勿分享节点、密钥或订阅地址。',
            'View privately. Keep nodes, secrets and URLs private.',
          ),
          t('继续', 'Continue'),
        ) ||
        !mounted) {
      return;
    }
    if (!_current(origin, scope)) return;
    final data = readOnly ?? origin.values;
    final sourceUnknown = origin.document.input.parts == null;
    var text = yaml.encode(data);
    try {
      if (!deepConfigEquals(parseMihomoSourceConfig(text), data)) {
        text = const JsonEncoder.withIndent('  ').convert(data);
      }
    } catch (_) {
      text = const JsonEncoder.withIndent('  ').convert(data);
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => EditorPage(
          title:
              title ??
              (sourceUnknown
                  ? t('仅规范化值 · 只读', 'Normalized values · Read only')
                  : t('YAML 草稿', 'YAML draft')),
          content: text,
          onPop: (_, _, content) async =>
              content == text ||
              await _confirm(
                t('放弃 YAML 修改？', 'Discard YAML changes?'),
                t(
                  '离开后将丢失未确认的内容。',
                  'Unsaved text has not been added to the draft.',
                ),
                t('放弃', 'Discard'),
              ),
          onSave: readOnly != null || sourceUnknown
              ? null
              : (c, _, content) {
                  if (!_current(origin, scope)) return;
                  try {
                    final next = parseMihomoSourceConfig(content);
                    if (changesManagedFields(draft.values, next)) {
                      throw const FormatException();
                    }
                    _update(() => draft.values = next);
                    _open([]);
                    Navigator.of(c).pop();
                    _message(
                      t(
                        '已记录修改，请确认后保存',
                        'Added to draft. Review changes to save.',
                      ),
                    );
                  } catch (_) {
                    ScaffoldMessenger.of(c).showSnackBar(
                      SnackBar(
                        content: Text(
                          t(
                            '请检查 YAML，平台托管字段不可修改',
                            'Check YAML and managed fields',
                          ),
                        ),
                      ),
                    );
                  }
                },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.preview == null) {
      ref.listen(currentProfileIdProvider, (a, b) {
        if (a != b) {
          setState(() {
            if (dirty && snapshot != null) {
              suspended[draft.document.input.scope] = draft;
            }
            _expireEvidence();
            snapshot = null;
            path = [];
            fieldsOpen = widget.initialFields;
            filter = _initialFilter;
            query = '';
            search.clear();
            if (scroll.hasClients) scroll.jumpTo(0);
            _projection = null;
            dirty = false;
          });
          _load();
        }
      });
      ref.listen(isStartProvider, (_, _) => _changed());
      ref.listen(isSmartStoppedProvider, (_, _) => _changed());
      ref.listen(suspendProvider, (_, _) => _changed());
      ref.listen(activeScopeProvider, (_, _) => _changed());
      ref.listen(runtimeOverridesProvider, (_, _) => _changed());
      ref.listen(patchClashConfigProvider, (_, _) => _changed());
      ref.listen(networkSettingProvider, (_, _) => _changed());
      final id = ref.watch(currentProfileIdProvider);
      if (id != null) {
        ref.listen(setupStateProvider(id), (before, after) {
          if (before?.hasValue == true &&
              (after.isLoading || before?.value != after.value)) {
            _changed();
          }
        });
      }
    }
    final missingProfile =
        widget.preview == null && ref.watch(currentProfileIdProvider) == null;
    final title = _pageTitle;
    return PopScope(
      canPop:
          !dirty &&
          suspended.isEmpty &&
          path.isEmpty &&
          !_returnToOverview &&
          !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: CommonScaffold(
        title: title,
        backgroundColor: colors.background,
        body: snapshot == null
            ? Center(
                child: failed
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_standalone case final device?) ...[
                              device,
                              const SizedBox(height: 20),
                            ],
                            Text(
                              missingProfile
                                  ? t(
                                      '请先在配置页选择订阅。',
                                      'Add or select a profile on the Profiles page first.',
                                    )
                                  : t(
                                      '无法读取订阅。如果使用了脚本，请先启动一次。',
                                      'Choose an available profile. Scripts need one successful application.',
                                    ),
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: _load,
                              child: Text(t('重试', 'Retry')),
                            ),
                          ],
                        ),
                      )
                    : const CircularProgressIndicator(),
              )
            : Column(
                children: [
                  if (busy) const LinearProgressIndicator(),
                  Expanded(
                    child: AbsorbPointer(absorbing: busy, child: _body()),
                  ),
                  if (dirty)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        child: Row(
                          children: [
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      if (await _discard() && mounted) {
                                        _update(
                                          () => draft.switchScope(draft.global),
                                        );
                                        _open([]);
                                      }
                                    },
                              child: Text(t('放弃', 'Discard')),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton(
                                onPressed: busy ? null : _save,
                                child: Text(t('查看修改', 'Review changes')),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  String _filterLabel(RuntimeFilter value) => switch (value) {
    RuntimeFilter.all => t('全部设置', 'All settings'),
    RuntimeFilter.supplied => t('订阅已提供', 'Supplied'),
    RuntimeFilter.additions => t('默认与补全', 'Defaults & additions'),
    RuntimeFilter.overrides => t('我的修改', 'My changes'),
    RuntimeFilter.differences => t('与当前运行对比', 'Compare with current settings'),
  };

  List<Object> _filteredRows() {
    final doc = draft.document;
    final raw = doc.input.parts?.source;
    final result = <Object>[];
    final paths = auditPaths([
      ?raw,
      projection.saved,
      draft.values,
      projection.intent,
      ?projection.proposed,
      ?projection.submitted,
      for (final section in ['parsed', 'live', 'matchesParsed', 'parsedCounts'])
        if (readback[section] case final Map data) Document.from(data),
    ]);
    final edits = <String>{
      for (final scope
          in filter == RuntimeFilter.overrides
              ? [draft.scope]
              : [globalScope, doc.input.scope])
        ...(scope == globalScope
                ? globalFor(draft.store, doc.input.scope)
                : editsIn(draft.store, scope))
            .keys,
    };
    final seen = <String>{};
    final groups = <RuntimeDifference, List<List<String>>>{};
    final counts = readback['parsedCounts'];
    for (final p in [
      ...paths,
      ...edits.map(pathOf),
      ...doc.conflicts.map(pathOf),
      if (filter == RuntimeFilter.differences) ...[
        ...projection.pinned.map(pathOf),
        ...draft.resetKeys.map(pathOf),
      ],
      if (counts is Map)
        for (final key in counts.keys) [key as String],
    ]) {
      if (!seen.add(jsonEncode(p))) continue;
      if (query.isNotEmpty &&
          !('${p.join('.')} ${_names[p.last] ?? ''}').toLowerCase().contains(
            query,
          )) {
        continue;
      }
      final present = containsPath(raw, p);
      final origin =
          filter == RuntimeFilter.additions || filter == RuntimeFilter.overrides
          ? fieldOrigin(doc, draft.values, p)
          : null;
      final include = switch (filter) {
        RuntimeFilter.all => true,
        RuntimeFilter.supplied => present,
        RuntimeFilter.additions =>
          containsPath(doc.inherited, p) &&
              (raw != null && !present ||
                  {
                    FieldOrigin.app,
                    FieldOrigin.dnsPreset,
                    FieldOrigin.dnsFallback,
                    FieldOrigin.automaticPort,
                    FieldOrigin.managed,
                    FieldOrigin.safety,
                  }.contains(origin)),
        RuntimeFilter.overrides =>
          edits.contains(jsonEncode(p)) ||
              origin == (draft.global ? FieldOrigin.global : FieldOrigin.local),
        RuntimeFilter.differences => false,
      };
      if (include) result.add(p);
      if (filter == RuntimeFilter.differences) {
        final reason = projection.compare(p, readback).main;
        if (reason != null) (groups[reason] ??= []).add(p);
      }
    }
    for (final reason in RuntimeDifference.values) {
      final items = groups[reason];
      if (items == null) continue;
      result.add(reason);
      result.addAll(_prioritize(items.cast<Object>()));
    }
    return result;
  }

  String _differenceLabel(RuntimeDifference reason) => switch (reason) {
    RuntimeDifference.conflict => t('设置冲突', 'Conflicting edits'),
    RuntimeDifference.live => t('实际使用的值不同', 'Submission vs runtime'),
    RuntimeDifference.parsedMismatch => t('读取结果与实际使用不同', 'Parsed vs runtime'),
    RuntimeDifference.parsed => t('读取结果与设置不同', 'Submission vs parsed'),
    RuntimeDifference.count => t('数量待核对', 'Check counts'),
    RuntimeDifference.noBaseline => t('没有可对比的设置', 'No comparable baseline'),
    RuntimeDifference.version => t('上次应用的设置不同', 'Submitted vs expected'),
    RuntimeDifference.draft => t('尚未保存的修改', 'Unsaved draft'),
    RuntimeDifference.configuration => t('应用调整过的设置', 'Composition changes'),
    RuntimeDifference.countOnly => t('仅数量相同', 'Only counts match'),
    RuntimeDifference.unverified => t('暂时无法确认', 'No reading'),
  };

  bool _hasComparableMatch() {
    for (final section in ['live', 'parsed', 'matchesParsed']) {
      final values = readback[section];
      if (values is! Map) continue;
      for (final p in auditPaths([Document.from(values)])) {
        if (('${p.join('.')} ${_names[p.last] ?? ''}').toLowerCase().contains(
              query,
            ) &&
            projection.compare(p, readback).main == null) {
          return true;
        }
      }
    }
    return false;
  }

  int _differenceCount(List<Object> rows) {
    return rows
        .takeWhile(
          (item) =>
              item != RuntimeDifference.unverified &&
              item != RuntimeDifference.countOnly,
        )
        .whereType<List<String>>()
        .length;
  }

  Widget _body() {
    final section = widget.section;
    final category =
        _home && section != null && section != RuntimeSection.edits;
    final inChanges =
        widget.section == RuntimeSection.edits && path.isEmpty && !fieldsOpen;
    final rows = category
        ? _sectionRows(section)
        : _home
        ? const <Object>[]
        : _rows();
    return ListView.builder(
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        16,
        6,
        16,
        28 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (path.isEmpty)
                _overview()
              else ...[
                if (draft.global)
                  Text(
                    t('所有订阅', 'All profiles'),
                    style: context.typography.sectionTitle,
                  ),
                _breadcrumbs(),
              ],
              if (!category && !inChanges) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        style: context.typography.rowTitle,
                        onChanged: (v) =>
                            setState(() => query = v.toLowerCase().trim()),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: colors.card,
                          prefixIcon: const SlIcon(SurgeIcons.search, size: 20),
                          hintStyle: context.typography.supporting.copyWith(
                            color: colors.textSecondary,
                          ),
                          hintText: t('搜索设置', 'Search settings'),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    if (path.isEmpty)
                      PopupMenuButton<RuntimeFilter>(
                        tooltip: t('筛选配置', 'Filter fields'),
                        icon: const SlIcon(SurgeIcons.filter),
                        initialValue: filter,
                        onSelected: (next) => setState(() {
                          fieldsOpen = true;
                          filter = next;
                        }),
                        itemBuilder: (context) => [
                          for (final option in RuntimeFilter.values)
                            if (!draft.global ||
                                option != RuntimeFilter.differences)
                              CheckedPopupMenuItem(
                                value: option,
                                checked: filter == option,
                                child: Text(_filterLabel(option)),
                              ),
                        ],
                      ),
                    IconButton(
                      onPressed: _add,
                      tooltip: t('添加字段', 'Add field'),
                      icon: const SlIcon(SurgeIcons.add),
                    ),
                  ],
                ),
              ],
              if (path.isEmpty && filter != RuntimeFilter.all)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const SlIcon(SurgeIcons.close, size: 16),
                    label: Text(
                      '${_filterLabel(filter)} · ${filter == RuntimeFilter.differences ? _differenceCount(rows) : rows.length}',
                    ),
                    onPressed: () => setState(() {
                      filter = RuntimeFilter.all;
                      fieldsOpen = true;
                    }),
                  ),
                ),
              if (inChanges || query.isNotEmpty) const SizedBox(height: 12),
              if (path.isEmpty &&
                  filter == RuntimeFilter.differences &&
                  !_hasLive)
                Text(
                  t(
                    '暂时无法确认实际使用情况。',
                    'No live values. Parsed and expected values are shown separately.',
                  ),
                  style: context.typography.supporting,
                ),
              if (_home && !category) ...[const SizedBox(height: 12), _tasks()],
              if (!_home && rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      inChanges
                          ? (draft.global
                                ? t(
                                    '还没有为所有订阅设置通用选项',
                                    'No changes for all profiles yet',
                                  )
                                : t(
                                    '还没有单独修改这份订阅',
                                    'No changes to this profile yet',
                                  ))
                          : filter == RuntimeFilter.differences &&
                                _hasComparableMatch()
                          ? t(
                              '可比项未见差异',
                              'No differences among comparable values',
                            )
                          : t('没有匹配项', 'No entries'),
                    ),
                  ),
                ),
            ],
          );
        }
        final item = rows[index - 1];
        if (item is Widget) return item;
        if (index == 1 && path.isNotEmpty && item is String) {
          return const SizedBox(height: 10);
        }
        if (item is String || item is RuntimeDifference) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(5, 17, 4, 7),
            child: Text(
              switch (item) {
                RuntimeDifference.countOnly || RuntimeDifference.unverified =>
                  '${_differenceLabel(item as RuntimeDifference)} · ${t('未计入差异', 'not counted')}',
                RuntimeDifference() => _differenceLabel(item),
                _ => item as String,
              },
              style: context.typography.sectionTitle.copyWith(
                color: colors.textSecondary,
              ),
            ),
          );
        }
        final first = index == 1 || rows[index - 2] is! List<String>;
        final last = index == rows.length || rows[index] is! List<String>;
        return _row(item as List<String>, first, last);
      },
    );
  }

  bool get _hasLive {
    final live = readback['live'];
    bool hasScalar(dynamic value) => value is Map
        ? value.values.any(hasScalar)
        : value is bool || value is num || value is String;
    return live is Map && hasScalar(live);
  }

  Future<void> _switchScope(bool global) async {
    final origin = draft;
    final scope = origin.scope;
    if (global == origin.global ||
        !await _discard() ||
        !_current(origin, scope)) {
      return;
    }
    _update(() {
      origin.switchScope(global);
      if (global && filter == RuntimeFilter.differences) {
        filter = RuntimeFilter.overrides;
      }
    });
    if (!global &&
        snapshot?.sampledAt != null &&
        DateTime.now().difference(snapshot!.sampledAt!) >
            const Duration(seconds: 30)) {
      _expireEvidence();
    }
    _armExpiry();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  String? get _stateHint {
    if (draft.global) {
      if (stale || snapshot!.status == InspectionStatus.stale) {
        return t(
          '连接已变化，保存前会重新检查所有订阅。',
          'Connection changed. All profiles will be checked before saving.',
        );
      }
      return t(
        '单独修改过的订阅会保留自己的设置。',
        'Individual profile settings take priority.',
      );
    }
    if (stale || snapshot!.status == InspectionStatus.stale) {
      return t(
        '连接已变化，刷新后查看最新状态。',
        'Connection changed. Refresh for current settings.',
      );
    }
    if (projection.previous && !_hasLive) {
      return t(
        '保存的设置和上次应用的不同',
        'Saved settings differ from the last applied version',
      );
    }
    if (projection.previous) {
      return t('上次的设置仍在使用', 'Previous settings are still in use');
    }
    if (suspended.isNotEmpty) {
      return t(
        '切回其他订阅可继续上次的修改。',
        'Switch back to continue your previous changes.',
      );
    }
    if (snapshot!.status == InspectionStatus.stopped) {
      return t('下次启动时使用', 'Used on next start');
    }
    if (snapshot!.status == InspectionStatus.failed) {
      return t('暂时无法确认正在使用的设置', 'Current settings are unavailable');
    }
    if (!_hasLive) return t('当前显示保存的设置', 'Showing saved settings');
    return null;
  }

  Widget _overview() {
    final doc = draft.document;
    final scopeLabel = draft.global
        ? t('所有订阅', 'All profiles')
        : t('仅此订阅', 'This profile');
    final name = draft.global ? null : snapshot!.profileName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: PopupMenuButton<bool>(
                key: const ValueKey('settings-scope'),
                tooltip: t('修改范围', 'Apply to'),
                initialValue: draft.global,
                onSelected: _switchScope,
                itemBuilder: (_) => [
                  for (final global in [false, true])
                    CheckedPopupMenuItem(
                      value: global,
                      checked: draft.global == global,
                      child: Text(
                        global
                            ? t('所有订阅', 'All profiles')
                            : t('仅此订阅', 'This profile'),
                      ),
                    ),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          [
                            scopeLabel,
                            if (name != null && name.trim().isNotEmpty) name,
                          ].join(' · '),
                          style: context.typography.rowTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: t('更多设置', 'More settings'),
              onSelected: _menu,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'refresh',
                  child: Text(t('刷新', 'Refresh')),
                ),
                if (!draft.global)
                  PopupMenuItem(
                    value: 'info',
                    child: Text(t('连接信息', 'Connection info')),
                  ),
                if (!draft.global)
                  PopupMenuItem(
                    value: 'compare',
                    child: Text(t('与当前运行对比', 'Compare with current settings')),
                  ),
                PopupMenuItem(
                  value: 'all',
                  child: Text(t('全部设置', 'All settings')),
                ),
                PopupMenuItem(
                  value: 'files',
                  child: Text(t('查看或编辑 YAML', 'View or edit YAML')),
                ),
                if (widget.section == RuntimeSection.edits &&
                    draft.existing.isNotEmpty)
                  PopupMenuItem(
                    value: 'reset',
                    child: Text(
                      t('恢复此范围的全部设置', 'Reset all changes in this scope'),
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (!(_initialFilter == RuntimeFilter.overrides &&
            !fieldsOpen &&
            !draft.global))
          if (_stateHint case final hint?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                hint,
                style: context.typography.supporting.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
        if (draft.global)
          if (draft.store[lastGlobalReview]?['unchecked'] case final int count)
            Text(
              t(
                '还有 $count 份订阅需要在启用时检查。',
                '$count profiles will be checked on activation.',
              ),
              style: context.typography.supporting,
            ),
        if (doc.conflicts.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const SlIcon(SurgeIcons.warning, size: 17),
              onPressed: _reviewConflicts,
              label: Text(
                t(
                  '有 ${doc.conflicts.length} 项修改未生效，点击处理',
                  'Review ${doc.conflicts.length} unapplied changes',
                ),
              ),
            ),
          ),
        if (_priority() case final String message)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              message,
              style: context.typography.supporting.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _details() async {
    await showDialog<void>(
      context: context,
      builder: (c) => ValueListenableBuilder(
        valueListenable: _evidenceRevision,
        builder: (_, _, _) {
          final time = snapshot?.sampledAt?.toLocal();
          final message =
              stale ||
                  snapshot == null ||
                  snapshot?.status == InspectionStatus.stale
              ? t('连接已变化，请刷新。', 'Connection changed. Refresh to check again.')
              : [
                  if (time != null && readback.isNotEmpty)
                    t(
                      '上次刷新 ${time.toString().substring(11, 19)}',
                      'Last refresh ${time.toString().substring(11, 19)}',
                    ),
                  if (_hasLive)
                    t('可查看部分正在使用的设置。', 'Some active settings are available.')
                  else if (readback['parsed'] is Map)
                    t(
                      '仅能读取配置，暂时无法确认实际使用情况。',
                      'Settings were read. Their use is unconfirmed.',
                    )
                  else if (readback['android'] is Map)
                    t('仅有手机 VPN 信息。', 'Only VPN information is available.')
                  else
                    _stateHint ?? t('暂时无法确认。', 'Unavailable.'),
                  if (widget.section == RuntimeSection.dns) _dnsStatus,
                ].join('\n');
          return AlertDialog(
            title: Text(
              t('连接信息', 'Connection info'),
              textAlign: TextAlign.center,
            ),
            content: SingleChildScrollView(child: Text(message)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(t('关闭', 'Close')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _files() async {
    final origin = draft;
    final scope = origin.scope;
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) {
        final options = <String, String>{
          'edit': t('编辑设置', 'Edit settings'),
          'resolved': t('查看修改后的配置', 'Preview changes'),
          if (origin.document.input.parts != null) ...{
            'source': t('订阅提供的设置', 'Profile settings'),
            'normalized': t('应用调整前的设置', 'Before app adjustments'),
          },
          if (snapshot?.confirmed?.document != null)
            'submitted': t('上次应用的配置', 'Last applied settings'),
          if (readback.isNotEmpty) 'live': t('连接详情', 'Connection details'),
          'legacy': t('旧版设置', 'Legacy settings'),
        };
        return SimpleDialog(
          title: const Text('YAML', textAlign: TextAlign.center),
          children: [
            for (final e in options.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, e.key),
                child: Text(e.value),
              ),
          ],
        );
      },
    );
    if (action == null || !_current(origin, scope)) return;
    if (action == 'edit') {
      await _yaml();
      return;
    }
    if (action == 'submitted' && snapshot?.confirmed?.document == null ||
        action == 'live' && readback.isEmpty) {
      return;
    }
    await _menu(action);
  }

  Future<void> _menu(String item) async {
    switch (item) {
      case 'info':
        await _details();
      case 'compare':
        _showFields(RuntimeFilter.differences);
      case 'all':
        _showFields(RuntimeFilter.all);
      case 'files':
        await _files();
      case 'refresh':
        if (await _discard() && mounted) await _load();
      case 'reset':
        final origin = draft;
        final scope = origin.scope;
        if (await _confirm(
              draft.global
                  ? t('清除对所有订阅的修改？', 'Clear global overrides?')
                  : t('清除此订阅的全部修改？', 'Clear profile overrides?'),
              t(
                '将恢复跟随，订阅原文不变。保存前可以撤销。',
                'The draft will inherit again. Source values stay intact. You can discard before saving.',
              ),
              t('恢复跟随', 'Reset draft'),
            ) &&
            _current(origin, scope)) {
          _update(() => draft.reset());
        }
      case 'source':
        await _yaml(
          readOnly: draft.document.input.parts!.source,
          title: t('订阅提供的设置', 'Profile settings'),
        );
      case 'normalized':
        await _yaml(
          readOnly: draft.document.input.parts?.normalized,
          title: t('应用调整前的设置', 'Before app adjustments'),
        );
      case 'resolved':
        try {
          final doc = draft.resolved;
          // HTTP cache locations are assigned by the materializer, including
          // for newly added providers. Never show a subscription path as owned.
          for (final section in ['proxy-providers', 'rule-providers']) {
            final entries = doc[section];
            if (entries is! Map) continue;
            for (final e in entries.entries) {
              if (e.value is! Map || e.value['type'] != 'http') continue;
              final old = draft.document.submitted[section]?[e.key];
              e.value['path'] = old is Map && old['url'] == e.value['url']
                  ? old['path']
                  : t('由应用分配', 'App assigned');
            }
          }
          await _yaml(readOnly: doc, title: t('合成预览', 'Effective draft'));
        } catch (_) {
          if (mounted) _message(t('无法合成，请核对字段和端口', 'Check fields and ports'));
        }
      case 'submitted':
        await _yaml(
          readOnly: snapshot!.confirmed!.document!.submitted,
          title: t('上次应用的设置', 'Last submission'),
        );
      case 'live':
        await _yaml(readOnly: readback, title: t('当前连接信息', 'Connection info'));
      case 'legacy':
        await _yaml(
          readOnly:
              jsonDecode(jsonEncode(draft.settings.patchClashConfig))
                  as Document,
          title: t('已存设置', 'Stored settings'),
        );
    }
  }
}
