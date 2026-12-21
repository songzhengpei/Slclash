import 'dart:convert';

import 'package:fl_clash/common/picker.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/diagnostics/report.dart';
import 'package:fl_clash/views/activity.dart' show activityLevel;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

bool _zh(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'zh';

List<PopupMenuItemData> betaLogActions(
  BuildContext context,
  ValueChanged<LogLevel?> choose,
) {
  final zh = _zh(context);
  return [
    PopupMenuItemData(
      icon: SurgeIcons.monitorHealth,
      label: zh ? '运行体检' : 'Diagnostics',
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const BetaDiagnosticsView()),
      ),
    ),
    PopupMenuItemData(
      icon: SurgeIcons.filter,
      label: zh ? '按日志级别筛选' : 'Filter by level',
      subItems: [
        PopupMenuItemData(
          label: zh ? '全部级别' : 'All levels',
          onPressed: () => choose(null),
        ),
        for (final level in LogLevel.values)
          if (level != LogLevel.silent)
            PopupMenuItemData(
              label: activityLevel(context, level),
              onPressed: () => choose(level),
            ),
      ],
    ),
  ];
}

class BetaDiagnosticsView extends StatefulWidget {
  const BetaDiagnosticsView({super.key});

  @override
  State<BetaDiagnosticsView> createState() => _BetaDiagnosticsViewState();
}

class _BetaDiagnosticsViewState extends State<BetaDiagnosticsView> {
  int _hours = 24;
  DiagnosticSnapshot? _snapshot;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load(BetaDiagnostics.read);
  }

  Future<void> _load(Future<DiagnosticSnapshot> Function() action) async {
    if (!_busy) setState(() => _busy = true);
    DiagnosticSnapshot? value;
    try {
      value = await action();
    } catch (_) {
      // Do not expose native exception details or leave a stale report visible.
    }
    if (!mounted) return;
    setState(() {
      _snapshot = value;
      _busy = false;
    });
  }

  Future<void> _clear({required bool disable}) async {
    final zh = _zh(context);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(
          disable
              ? (zh ? '关闭并清空记录？' : 'Stop and erase records?')
              : (zh ? '清空体检记录？' : 'Clear diagnostic records?'),
        ),
        content: Text(
          zh
              ? '本机体检记录将被删除。已导出的文件不受影响。'
              : 'This permanently deletes local diagnostics. Exported reports are unaffected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(zh ? '取消' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: SurgeTheme.of(context).red,
            ),
            child: Text(
              disable
                  ? (zh ? '关闭并清空' : 'Stop and erase')
                  : (zh ? '确认清空' : 'Erase'),
            ),
          ),
        ],
      ),
    );
    if (mounted && accepted == true) {
      await _load(
        disable
            ? () => BetaDiagnostics.setEnabled(false)
            : BetaDiagnostics.clear,
      );
    }
  }

  Future<void> _save() async {
    final zh = _zh(context);
    setState(() => _busy = true);
    String? message;
    try {
      // Re-read to apply retention and opt-out even if the view stayed open.
      final fresh = await BetaDiagnostics.read();
      if (!mounted) return;
      _snapshot = fresh;
      if (!fresh.enabled) return;
      final report = DiagnosticReport(fresh, hours: _hours, zh: zh);
      final path = await picker.saveFile(
        report.fileName,
        utf8.encode(report.toText()),
      );
      if (path != null) message = zh ? '已导出体检摘要' : 'Summary exported';
    } catch (_) {
      message = zh ? '导出失败，请重试' : 'Export failed. Try again.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (message != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = _zh(context);
    final snapshot = _snapshot;
    final retry = zh ? '刷新' : 'Refresh';
    final surge = SurgeTheme.of(context);
    return CommonScaffold(
      title: zh ? '运行体检' : 'Diagnostics',
      backgroundColor: surge.background,
      isLoading: _busy,
      appBarActions: [
        SlAppBarIconAction(
          icon: SurgeIcons.refresh,
          tooltip: retry,
          enabled: !_busy,
          onPressed: () => _load(BetaDiagnostics.read),
        ),
      ],
      body: snapshot == null
          ? Center(
              child: _busy
                  ? const CircularProgressIndicator()
                  : SingleChildScrollView(
                      child: Column(
                        children: [
                          TextButton(
                            onPressed: () => _load(BetaDiagnostics.read),
                            child: Text(
                              zh
                                  ? '无法读取体检记录，点击重试'
                                  : 'Diagnostics unavailable. Retry',
                            ),
                          ),
                          TextButton(
                            onPressed: () => _clear(disable: true),
                            child: Text(
                              zh ? '关闭并清空记录' : 'Stop and erase records',
                            ),
                          ),
                        ],
                      ),
                    ),
            )
          : AbsorbPointer(absorbing: _busy, child: _content(snapshot, zh)),
    );
  }

  Widget _content(DiagnosticSnapshot snapshot, bool zh) {
    final report = DiagnosticReport(snapshot, hours: _hours, zh: zh);
    final surge = SurgeTheme.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        SurgeSection(
          footer: zh
              ? '只在本机记录当前版本的运行情况，最多保留 7 天或 1 MB。不会上传，关闭时清空。'
              : 'Stores data for this version on this device for up to 7 days or 1 MB. Nothing is uploaded. Turning this off erases the records.',
          children: [
            SurgeListTile(
              title: zh ? '本地运行记录' : 'Record locally',
              showDivider: false,
              trailing: Switch.adaptive(
                value: snapshot.enabled,
                onChanged: (enabled) => enabled
                    ? _load(() => BetaDiagnostics.setEnabled(true))
                    : _clear(disable: true),
              ),
            ),
            ExpansionTile(
              title: Text(
                zh ? '记录哪些内容' : 'What is recorded',
                style: context.typography.rowTitle,
              ),
              shape: const Border(),
              collapsedShape: const Border(),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(
                  zh
                      ? '仅记录当前 ${DiagnosticBuild.current.label} 包的活动，包括事件类别、次数、时段、耗时、进程退出原因和内存用量范围。不记录网址、IP、节点名称或原始日志。'
                      : 'Records event categories, counts, times, durations, process exit reasons and memory ranges for this ${DiagnosticBuild.current.label} app. Excludes URLs, IPs, node names and raw logs.',
                  style: context.typography.supporting,
                ),
              ],
            ),
          ],
        ),
        if (snapshot.enabled)
          Padding(
            padding: EdgeInsets.fromLTRB(
              surge.spacing.pagePadding,
              0,
              surge.spacing.pagePadding,
              12,
            ),
            child: SurgeSegmentedControl<int>(
              value: _hours,
              items: [
                SurgeSegmentedItem(
                  value: 24,
                  label: zh ? '近 24 小时' : '24 hours',
                ),
                SurgeSegmentedItem(value: 168, label: zh ? '近 7 天' : '7 days'),
              ],
              onChanged: (hours) => setState(() => _hours = hours),
            ),
          ),
        SurgeSection(
          padding: const EdgeInsets.all(16),
          footer: snapshot.enabled ? report.note : null,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(report.heading, style: context.typography.body),
            ),
          ],
        ),
        if (snapshot.enabled) ...[
          if (report.sections.isNotEmpty)
            SurgeSection(
              showDividers: true,
              children: [
                for (final section in report.sections)
                  ExpansionTile(
                    key: ValueKey((_hours, section.title, section.attention)),
                    initiallyExpanded: section.attention,
                    shape: const Border(),
                    title: Text(
                      section.title,
                      style: context.typography.rowTitle,
                    ),
                    subtitle: section.attention
                        ? Text(
                            report.attention,
                            style: context.typography.supporting.copyWith(
                              color: surge.orange,
                            ),
                          )
                        : null,
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final line in section.lines)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Text(
                            line,
                            style: context.typography.supporting,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          SurgeSection(
            children: [
              SurgeListTile(
                title: zh ? '导出体检摘要' : 'Export summary',
                onTap: _save,
              ),
              SurgeListTile(
                title: zh ? '清空记录' : 'Clear records',
                destructive: true,
                showDivider: false,
                onTap: () => _clear(disable: false),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
