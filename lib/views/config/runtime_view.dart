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
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'runtime_field_spec.dart';

part 'runtime_fields.dart';
part 'runtime_controls.dart';

const runtimeFieldNames = _names;

enum RuntimeFilter { all, supplied, additions, overrides, differences }

class RuntimeView extends ConsumerStatefulWidget {
  const RuntimeView({
    super.key,
    this.preview,
    this.initialFilter = RuntimeFilter.all,
    this.initialQuery = '',
  });
  final RuntimeFilter initialFilter;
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
  final _evidenceRevision = ValueNotifier<int>(0);
  void _expireEvidence() {
    stale = true;
    _evidenceRevision.value++;
  }

  RuntimeProjection? _projection;
  RuntimeProjection get projection => _projection ??= RuntimeProjection(draft);
  bool refreshPending = false;
  final suspended = <String, RuntimeDraft>{};
  List<String> path = [];
  late RuntimeFilter filter;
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
    search.text = widget.initialQuery;
    query = search.text.toLowerCase().trim();
    snapshot = widget.preview;
    WidgetsBinding.instance.addObserver(this);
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
    WidgetsBinding.instance.removeObserver(this);
    settingsRuntimeRecord.removeListener(_changed);
    _evidenceRevision.dispose();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _changed();
    } else if (state == AppLifecycleState.paused && mounted) {
      setState(_expireEvidence);
    }
  }

  void _changed() {
    if (!mounted) return;
    if (busy) {
      refreshPending = true;
      return;
    }
    if (dirty || ModalRoute.of(context)?.isCurrent == false) {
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
      stale = true;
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
        stale = restored != null;
        dirty = restored != null;
      });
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
    for (final key in draft.pinned) {
      lines.add(
        t(
          '固定当前值 · ${_displayPath(pathOf(key)).join('.')}',
          'Pin value · ${_displayPath(pathOf(key)).join('.')}',
        ),
      );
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
    if (draft.global) {
      lines.insert(
        0,
        t(
          '逐份校验所有订阅，单独覆写优先。检查协议类型、引用和端口，不会联网测试。',
          'Checks types, references and ports across profiles offline. Local edits win.',
        ),
      );
    }
    if (!await _confirm(
          t('确认修改', 'Review changes'),
          lines.join('\n\n'),
          t('校验并保存', 'Validate & save'),
        ) ||
        !mounted) {
      return;
    }
    if (!_current(origin, scope)) return;
    setState(() => busy = true);
    try {
      await commitDraft(
        ref,
        origin,
        acceptUnverified: (indices) async {
          if (!_current(origin, scope)) return false;
          final labels = indices.map((i) => '#$i').join(', ');
          return _confirm(
            t('部分脚本未校验', 'Unchecked scripts'),
            t(
              '订阅 $labels 缺少匹配的脚本结果，未运行脚本。全局覆写也会影响它们，可能在启用时失败。',
              'Profiles $labels have no matching script result. Scripts were not run. These edits may fail when applied.',
            ),
            t('仍保存全局覆写', 'Save global edits anyway'),
          );
        },
      );
      if (!mounted || !identical(snapshot?.draft, origin)) return;
      _message(t('覆写已保存，生效状态以回读为准', 'Saved. Check readback for activation.'));
      await _load();
    } catch (e) {
      if (!mounted || !identical(snapshot?.draft, origin)) return;
      setState(() {
        busy = false;
        if (refreshPending || e is StaleDraft) stale = true;
      });
      _message(
        e is InvalidDraft
            ? t(
                '未保存 · 订阅 #${e.ordinal} · ${e.field}，请核对该项或清除冲突覆写。',
                'Not saved · Profile #${e.ordinal} · ${e.field}. Check this field or clear conflicting edits.',
              )
            : e is UnverifiedScript
            ? t('已取消保存，草稿保留', 'Cancelled. Draft kept.')
            : e is StaleDraft
            ? t(
                '订阅或设置已变化，请刷新后重新编辑',
                'Profile or settings changed. Refresh before editing.',
              )
            : t(
                '未保存。请检查字段类型、端口冲突和规则引用。',
                'Could not save. Check field types, ports and rule references.',
              ),
      );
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
          title: title ?? t('YAML 草稿', 'YAML draft'),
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
          onSave: readOnly != null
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
    }
    final title = path.isEmpty || snapshot == null
        ? t('运行配置', 'Runtime config')
        : _displayPath(path).last;
    return PopScope(
      canPop: !dirty && suspended.isEmpty && path.isEmpty && !busy,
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
                              t(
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
    ]);
    final edits = <String>{
      for (final scope in [globalScope, doc.input.scope])
        ...editsIn(draft.store, scope).keys,
    };
    final seen = <String>{};
    for (final p in [...paths, ...edits.map(pathOf)]) {
      if (!seen.add(jsonEncode(p))) continue;
      if (query.isNotEmpty &&
          !('${p.join('.')} ${_names[p.last] ?? ''}').toLowerCase().contains(
            query,
          )) {
        continue;
      }
      final present = containsPath(raw, p);
      final origin = fieldOrigin(doc, draft.values, p);
      bool differs(dynamic other) =>
          containsPath(other, p) != containsPath(projection.saved, p) ||
          !deepConfigEquals(valueAt(other, p), valueAt(projection.saved, p));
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
              {
                FieldOrigin.local,
                FieldOrigin.global,
                FieldOrigin.conflict,
              }.contains(origin),
        RuntimeFilter.differences =>
          valueAt(readback['matchesParsed'], p) == false ||
              doc.conflicts.contains(jsonEncode(p)) ||
              differs(projection.intent) ||
              projection.changed(p) ||
              (present && differs(raw)) ||
              (snapshot!.confirmed?.document != null &&
                  differs(snapshot!.confirmed!.document!.submitted)) ||
              !deepConfigEquals(
                projection.field(p, readback).value,
                valueAt(projection.saved, p),
              ),
      };
      if (include) result.add(p);
    }
    return result;
  }

  Widget _body() {
    final rows = _rows();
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
                        hintText: t('搜索配置或 YAML 键', 'Search settings or YAML'),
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
                      onSelected: (next) => setState(() => filter = next),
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
                    label: Text('${_filterLabel(filter)} · ${rows.length}'),
                    onPressed: () => setState(() => filter = RuntimeFilter.all),
                  ),
                ),
              if (query.isNotEmpty) const SizedBox(height: 12),
              if (path.isEmpty &&
                  filter == RuntimeFilter.differences &&
                  !_hasLive)
                Text(
                  t(
                    '仅显示配置差异，未取得运行值。',
                    'Configuration differences only. Live values unavailable.',
                  ),
                  style: context.typography.supporting,
                ),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text(t('没有匹配项', 'No entries'))),
                ),
            ],
          );
        }
        final item = rows[index - 1];
        if (item is String) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(5, 17, 4, 7),
            child: Text(
              item,
              style: context.typography.sectionTitle.copyWith(
                color: colors.textSecondary,
              ),
            ),
          );
        }
        final first = index == 1 || rows[index - 2] is String;
        final last = index == rows.length || rows[index] is String;
        return _row(item as List<String>, first, last);
      },
    );
  }

  bool get _hasLive {
    final live = readback['live'];
    return live is Map && live.isNotEmpty;
  }

  Widget _overview() {
    final live = readback['live'];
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
    final facts = <String>[
      if (live is Map && live['mode'] is String) live['mode'] as String,
      if (live is Map && live['mixed-port'] is int)
        "${t('混合端口', 'Mixed port')} ${live['mixed-port']}",
      if (live is Map && live['ipv6'] is bool)
        "IPv6 ${live['ipv6'] == true ? t('开', 'on') : t('关', 'off')}",
    ];
    final doc = draft.document;
    final count = draft.existing.length;
    final pending =
        snapshot!.confirmed != null &&
        !deepConfigEquals(
          snapshot!.confirmed!.document?.submitted,
          doc.submitted,
        );
    return SurgeListSurface(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SlIcon(
                  SurgeIcons.fallback,
                  size: 8,
                  color: verified ? colors.green : colors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(info, style: context.typography.rowTitle)),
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
                        child: Text(t('订阅原始值', 'Source values')),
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
                    if (snapshot!.confirmed != null)
                      PopupMenuItem(
                        value: 'submitted',
                        child: Text(t('上次提交', 'Last submission')),
                      ),
                    if (readback.isNotEmpty)
                      PopupMenuItem(
                        value: 'live',
                        child: Text(
                          t('内核与 Android 回读', 'Core & Android readback'),
                        ),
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
            if (snapshot!.profileName case final String name)
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.rowTitle,
              ),
            if (facts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  facts.join('   ·   '),
                  style: context.typography.supporting.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            if (suspended.isNotEmpty)
              Text(
                t(
                  '其他订阅的草稿已暂存，切回后可继续编辑。',
                  'Other drafts are kept until you leave.',
                ),
                style: context.typography.supporting,
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Text(
                t('编辑范围', 'Editing scope'),
                style: context.typography.supporting.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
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
            const SizedBox(height: 10),
            Text(
              '${t('已存覆写', 'Saved edits')} $count  ·  ${draft.global ? t('单独覆写优先', 'Local edits win') : t('订阅更新后保留', 'Kept on refresh')}',
              style: context.typography.supporting.copyWith(
                color: colors.textSecondary,
              ),
            ),
            for (final skipped in doc.conflicts)
              if (draft.existing.containsKey(skipped) &&
                  !draft.resetAll &&
                  !draft.resetKeys.contains(skipped))
                TextButton(
                  onPressed: () => _update(() => draft.reset(pathOf(skipped))),
                  child: Text(
                    t(
                      '清除失效覆写 · ${_displayPath(pathOf(skipped)).join('.')}',
                      'Remove conflict · ${_displayPath(pathOf(skipped)).join('.')}',
                    ),
                  ),
                ),
            if (stale ||
                pending ||
                doc.input.script ||
                doc.conflicts.isNotEmpty)
              Text(
                [
                  if (stale || pending)
                    t('有变化待核对，请刷新', 'Changes pending confirmation'),
                  if (doc.input.script)
                    t('沿用上次脚本结果', 'Using last script result'),
                  if (doc.conflicts.isNotEmpty)
                    t('源列表已变化，部分覆写已跳过', 'Changed lists caused skipped edits'),
                  for (final key in doc.conflicts)
                    _displayPath(pathOf(key)).join('.'),
                ].join(' · '),
                style: context.typography.supporting.copyWith(
                  color: colors.orange,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _menu(String item) async {
    switch (item) {
      case 'refresh':
        if (await _discard() && mounted) await _load();
      case 'reset':
        _update(() => draft.reset());
      case 'source':
        await _yaml(
          readOnly: draft.document.input.parts!.source,
          title: t('订阅原始值', 'Source values'),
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
