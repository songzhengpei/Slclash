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

import 'listener_risk.dart';
import 'runtime_trial.dart';
import 'network_evidence.dart';
import 'runtime_field_spec.dart';
import 'runtime_outbound.dart';
import 'runtime_task_row.dart';

part 'runtime_fields.dart';
part 'runtime_controls.dart';
part 'runtime_tasks.dart';
part 'runtime_protocol_editor.dart';
part 'runtime_rule_editor.dart';

const runtimeFieldNames = _names;

enum RuntimeFilter { all, supplied, additions, overrides, differences }

class RuntimeView extends ConsumerStatefulWidget {
  const RuntimeView({
    super.key,
    this.preview,
    this.initialFilter = RuntimeFilter.all,
    this.initialFields = false,
    this.initialQuery = '',
  });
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
    filter = widget.initialFilter;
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
        t('已保存的覆写不会改变。', 'Saved overrides will be kept.'),
        t('放弃', 'Discard'),
      );
  Future<void> _back() async {
    if (busy) return;
    if (path.isNotEmpty) {
      _open(path.sublist(0, path.length - 1));
      return;
    }
    if (_returnToOverview) {
      setState(() {
        fieldsOpen = false;
        filter = RuntimeFilter.all;
      });
      _open([]);
      return;
    }
    if (suspended.isNotEmpty &&
        !await _confirm(
          t('离开并放弃暂存草稿？', 'Discard other drafts?'),
          t(
            '切换订阅时暂存的草稿只在本页保留。',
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
          '当前范围无待处理项。请核对另一范围或保存草稿。',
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
                  '来源、协议或上游内容已变化，或此项只允许在本订阅设置。此操作只写入草稿，之后可重新编辑。',
                  'The source, protocol or upstream changed, or this field requires a local edit. Reset in the draft, then edit again.',
                ),
          t('写入草稿', 'Update draft'),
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
      lines.add(t('清除本层覆写，重新跟随上层配置', 'Clear overrides at this scope'));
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
      lines.add(
        t('dns.ipv6 预计提交  $from → $after', 'dns.ipv6 expected  $from → $after'),
      );
    }
    if (projection.nextDns?.constrained == true) {
      lines.add(
        t(
          'DNS IPv6 受内核 IPv6 限制，预计提交为关闭。',
          'Core IPv6 is off. DNS IPv6 will remain off.',
        ),
      );
    }

    if (lines.isEmpty) {
      lines.add(
        t('清除所选覆写并重新跟随上层配置', 'Clear selected overrides and inherit again'),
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
                  '未确认的文本还没有写入草稿。',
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
                        '已写入草稿，确认修改后保存',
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
    final title = path.isEmpty || snapshot == null
        ? t('运行配置', 'Runtime config')
        : path.length == 1 && path.first == 'dns'
        ? 'DNS'
        : _displayPath(path).last;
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
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              missingProfile
                                  ? t(
                                      '请先在配置页添加或选择订阅。',
                                      'Add or select a profile on the Profiles page first.',
                                    )
                                  : t(
                                      '暂时无法读取配置。请选择有效订阅，脚本订阅需要先成功应用一次。',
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
                              child: Text(t('撤销草稿', 'Discard')),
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
    RuntimeFilter.all => t('全部字段', 'All fields'),
    RuntimeFilter.supplied => t('订阅已提供', 'Supplied'),
    RuntimeFilter.additions => t('默认与补全', 'Defaults & additions'),
    RuntimeFilter.overrides => t('已存覆写', 'Overrides'),
    RuntimeFilter.differences => t('运行差异', 'Differences'),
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
    RuntimeDifference.conflict => t('覆写冲突', 'Conflicting edits'),
    RuntimeDifference.live => t('提交与运行不同', 'Submission vs runtime'),
    RuntimeDifference.parsedMismatch => t('解析与运行不同', 'Parsed vs runtime'),
    RuntimeDifference.parsed => t('提交与解析不同', 'Submission vs parsed'),
    RuntimeDifference.count => t('数量待核对', 'Check counts'),
    RuntimeDifference.noBaseline => t('缺少可比基准', 'No comparable baseline'),
    RuntimeDifference.version => t('上次提交与当前预计不同', 'Submitted vs expected'),
    RuntimeDifference.draft => t('未保存草稿', 'Unsaved draft'),
    RuntimeDifference.configuration => t('配置合成变化', 'Composition changes'),
    RuntimeDifference.countOnly => t('仅数量相同', 'Only counts match'),
    RuntimeDifference.unverified => t('缺少回读', 'No reading'),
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
    final rows = _home ? const <Object>[] : _rows();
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
              if (path.isEmpty) _overview() else _breadcrumbs(),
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
                        hintText: t('搜索配置或键', 'Search fields'),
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
              if (path.isEmpty && filter != RuntimeFilter.all)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const SlIcon(SurgeIcons.close, size: 16),
                    label: Text(
                      '${_filterLabel(filter)} · ${filter == RuntimeFilter.differences ? _differenceCount(rows) : rows.length}',
                    ),
                    onPressed: () => setState(() => filter = RuntimeFilter.all),
                  ),
                ),
              if (query.isNotEmpty) const SizedBox(height: 12),
              if (path.isEmpty &&
                  filter == RuntimeFilter.differences &&
                  !_hasLive)
                Text(
                  t(
                    '未取得运行值，解析和预计值仅供参考。',
                    'No live values. Parsed and expected values are shown separately.',
                  ),
                  style: context.typography.supporting,
                ),
              if (_home) ...[const SizedBox(height: 12), _tasks()],
              if (!_home && rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      filter == RuntimeFilter.differences &&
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

  Widget _overview() {
    final parsed = readback['parsed'];
    final verified = _hasLive;
    final info = stale || snapshot!.status == InspectionStatus.stale
        ? t('快照已过期', 'Stale snapshot')
        : verified
        ? t('部分字段已回读', 'Partial readback')
        : parsed is Map && parsed.isNotEmpty
        ? t('内核解析快照', 'Parsed snapshot')
        : readback['android'] is Map
        ? t('Android 服务参数', 'Android service')
        : snapshot!.status == InspectionStatus.failed
        ? t('回读失败 · 仅预览', 'Read failed · Preview')
        : snapshot!.status == InspectionStatus.stopped
        ? t('未运行 · 配置预览', 'Stopped · Preview')
        : t('配置预览', 'Preview');
    final doc = draft.document;
    final time = snapshot!.sampledAt?.toLocal();
    final checked = time == null || readback.isEmpty
        ? _hasLive
              ? t('核对时间未知', 'Sample time unknown')
              : t('未核对', 'Unchecked')
        : t(
            '核对 ${time.toString().substring(11, 19)}',
            'Checked ${time.toString().substring(11, 19)}',
          );
    final count = widget.preview == null && draft.global
        ? ref.read(profilesProvider).length
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(info, style: context.typography.rowTitle),
                  Text(
                    [
                      if (snapshot!.profileName case final String name) name,
                      checked,
                    ].join(' · '),
                    style: context.typography.supporting.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => _yaml(),
              child: Text(
                'YAML',
                style: context.typography.rowTitle.copyWith(
                  color: colors.primary,
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: t('配置操作', 'Options'),
              onSelected: _menu,
              itemBuilder: (c) => [
                PopupMenuItem(
                  value: 'refresh',
                  child: Text(t('重新读取', 'Refresh')),
                ),
                if (doc.input.parts != null)
                  PopupMenuItem(
                    value: 'source',
                    child: Text(t('订阅源值 · 重新编码', 'Re-encoded source')),
                  ),
                if (doc.input.parts != null)
                  PopupMenuItem(
                    value: 'normalized',
                    child: Text(t('内核规范化', 'Normalized values')),
                  ),
                PopupMenuItem(
                  value: 'resolved',
                  child: Text(t('预览合成结果', 'Preview effective draft')),
                ),
                if (snapshot!.confirmed?.document != null)
                  PopupMenuItem(
                    value: 'submitted',
                    child: Text(t('上次提交', 'Last submission')),
                  ),
                if (readback.isNotEmpty)
                  PopupMenuItem(
                    value: 'live',
                    child: Text(t('内核与 Android 回读', 'Core & Android readback')),
                  ),
                PopupMenuItem(
                  value: 'legacy',
                  child: Text(t('已存的旧版设置', 'Stored legacy settings')),
                ),
                PopupMenuItem(
                  value: 'reset',
                  child: Text(t('清除此范围的字段覆写', 'Reset field edits')),
                ),
              ],
            ),
          ],
        ),
        if (draft.store[lastGlobalReview]?['unchecked'] case final int count)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              t(
                '上次全局试算有 $count 份脚本订阅未核实，启用时会再检查。',
                'Last global review skipped $count script profiles. Checked on activation.',
              ),
              style: context.typography.supporting,
            ),
          ),
        if (doc.conflicts.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const SlIcon(SurgeIcons.warning, size: 17),
              onPressed: _reviewConflicts,
              label: Text(
                t(
                  '检查冲突 · ${doc.conflicts.length} 项覆写未应用',
                  'Review conflicts · ${doc.conflicts.length} edits skipped',
                ),
              ),
            ),
          )
        else if (_priority() case final String message)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              message,
              style: context.typography.supporting.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: colors.fill,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            children: [
              for (final global in [false, true])
                Expanded(
                  child: Semantics(
                    selected: global == draft.global,
                    button: true,
                    child: GestureDetector(
                      onTap: () async {
                        if (global == draft.global) return;
                        if (await _discard() && mounted) {
                          _update(() => draft.switchScope(global));
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          vertical: 9,
                          horizontal: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: global == draft.global
                              ? _selectedColor(colors)
                              : Colors.transparent,
                        ),
                        child: Text(
                          global
                              ? t('全局', 'Global')
                              : t('当前订阅', 'This profile'),
                          textAlign: TextAlign.center,
                          style: context.typography.rowTitle.copyWith(
                            color: global == draft.global
                                ? colors.textPrimary
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        if (draft.global)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              count == null
                  ? t('影响全部订阅，单独覆写优先。', 'All profiles. Local overrides win.')
                  : t(
                      '影响 $count 份订阅，单独覆写优先。',
                      'Applies to $count profiles. Local overrides win.',
                    ),
              style: context.typography.supporting.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _menu(String item) async {
    switch (item) {
      case 'refresh':
        if (await _discard() && mounted) await _load();
      case 'reset':
        final origin = draft;
        final scope = origin.scope;
        if (await _confirm(
              draft.global
                  ? t('清除全局字段覆写？', 'Clear global overrides?')
                  : t('清除本订阅字段覆写？', 'Clear profile overrides?'),
              t(
                '草稿将恢复上层配置，订阅原文不变。确认保存前可撤销。',
                'The draft will inherit again. Source values stay intact. You can discard before saving.',
              ),
              t('恢复到草稿', 'Reset draft'),
            ) &&
            _current(origin, scope)) {
          _update(() => draft.reset());
        }
      case 'source':
        await _yaml(
          readOnly: draft.document.input.parts!.source,
          title: t('订阅源值 · 重新编码', 'Re-encoded source'),
        );
      case 'normalized':
        await _yaml(
          readOnly: draft.document.input.parts?.normalized,
          title: t('内核规范化', 'Normalized'),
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
          title: t('上次提交', 'Last submission'),
        );
      case 'live':
        await _yaml(readOnly: readback, title: t('运行回读', 'Runtime readback'));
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

Color _selectedColor(SurgeTheme colors) =>
    colors.background.computeLuminance() < .2
    ? Color.alphaBlend(colors.textPrimary.withValues(alpha: .15), colors.fill)
    : colors.elevatedCard;
