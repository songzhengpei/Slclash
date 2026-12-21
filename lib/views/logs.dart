import 'dart:convert';

import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/views/beta_diagnostics.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

String logLevelSummary(Iterable<Log> logs) {
  final counts = <LogLevel, int>{};
  for (final log in logs) {
    counts.update(log.logLevel, (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    'level,count',
    for (final level in LogLevel.values)
      if (counts.containsKey(level)) '${level.name},${counts[level]}',
  ].join('\n');
}

class LogsView extends ConsumerStatefulWidget {
  const LogsView({super.key, this.renewal = useR45});
  final bool renewal;

  @override
  ConsumerState<LogsView> createState() => _LogsViewState();
}

class _LogsViewState extends ConsumerState<LogsView> {
  static const _surfaceBottomPadding = 8.0;
  static const _fabListEndPadding = 88.0;

  final _logsStateNotifier = ValueNotifier<LogsState>(const LogsState());
  late ScrollController _scrollController;

  List<Log> _logs = [];
  LogLevel? _level;

  @override
  void initState() {
    super.initState();
    _logs = ref.read(logsProvider).list;
    _scrollController = ScrollController();
    _logsStateNotifier.value = _logsStateNotifier.value.copyWith(logs: _logs);
    ref.listenManual(logsProvider.select((state) => VM(state.list)), (
      prev,
      next,
    ) {
      if (prev != next) {
        final isEquality = logListEquality.equals(prev?.a, next.a);
        if (!isEquality) {
          _logs = next.a;
          updateLogsThrottler();
        }
      }
    });
  }

  List<SlAppBarAction> _buildActions() {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return [
      SlAppBarOverflowAction(
        tooltip: context.appLocalizations.more,
        popup: CommonPopupMenu(
          items: [
            if (BetaDiagnostics.available)
              ...betaLogActions(
                context,
                (level) => setState(() => _level = level),
              ),
            PopupMenuItemData(
              icon: SurgeIcons.save,
              label: context.appLocalizations.exportLogs,
              subItems: [
                PopupMenuItemData(
                  label: zh ? '导出各级别条数' : 'Export level counts',
                  onPressed: () => _handleExport(raw: false),
                ),
                PopupMenuItemData(
                  label: zh ? '导出原始日志' : 'Export raw logs',
                  onPressed: () => _handleExport(raw: true),
                ),
              ],
            ),
            PopupMenuItemData(
              icon: SurgeIcons.delete,
              label: zh ? '清空日志' : 'Clear logs',
              onPressed: _clearLogs,
            ),
          ],
        ),
      ),
    ];
  }

  // The scaffold owns the search field and keyword chips. Recreate them
  // together so a cleared filter cannot reappear on the next rebuild.
  int _filterRevision = 0;

  void _clearFilters() {
    setState(() {
      _filterRevision++;
      _level = null;
      _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
        query: '',
        keywords: const [],
      );
    });
  }

  void _onSearch(String value) {
    _logsStateNotifier.value = _logsStateNotifier.value.copyWith(query: value);
  }

  void _onKeywordsUpdate(List<String> keywords) {
    if (!mounted) return;
    final names = {
      for (final level in LogLevel.values)
        activityLevel(context, level): level.name,
    };
    _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
      keywords: [for (final key in keywords) names[key] ?? key],
    );
  }

  @override
  void dispose() {
    _logsStateNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _clearLogs() async {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final confirmed = await globalState.showMessage(
      danger: true,
      title: zh ? '清空日志' : 'Clear logs',
      message: TextSpan(
        text: zh
            ? '清空全部日志，包括筛选隐藏的记录。已导出的文件不受影响。'
            : 'Clear all logs in memory, including hidden entries. Exported files are unaffected.',
      ),
      confirmText: zh ? '清空' : 'Clear',
    );
    if (!mounted || confirmed != true) return;
    final logs = ref.read(logsProvider.notifier)..flushNow();
    logs.value = FixedList<Log>(logs.value.maxLength);
    _logs = [];
    _logsStateNotifier.value = _logsStateNotifier.value.copyWith(logs: []);
  }

  Future<void> _handleExport({required bool raw}) async {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final l = context.appLocalizations;
    if (raw) {
      final confirmed = await globalState.showMessage(
        danger: true,
        title: zh ? '导出原始日志' : 'Export raw logs',
        message: TextSpan(
          text: zh
              ? '将导出全部日志，包括筛选隐藏的记录。可能含网址、IP、节点名或登录信息，请妥善保管。'
              : 'Raw logs include hidden entries and may contain URLs, IPs, proxy names or credentials. Save only to a trusted location.',
        ),
        confirmText: zh ? '导出原始日志' : 'Export raw logs',
      );
      if (!mounted || confirmed != true) return;
    }
    try {
      final logs = ref.read(logsProvider.notifier)..flushNow();
      final saved = raw
          ? await logs.exportLogs()
          : await picker.saveFile(
                  'SlClash-log-summary.csv',
                  utf8.encode(logLevelSummary(logs.value.list)),
                ) !=
                null;
      if (mounted && saved) context.showNotifier(l.exportSuccess);
    } catch (_) {
      if (mounted) {
        context.showNotifier(zh ? '导出失败，请重试' : 'Export failed. Try again.');
      }
    }
  }

  void updateLogsThrottler() {
    throttler.call(FunctionTag.logs, () {
      if (!mounted) {
        return;
      }
      final isEquality = logListEquality.equals(
        _logs,
        _logsStateNotifier.value.logs,
      );
      if (isEquality) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
            logs: _logs,
          );
        }
      });
    }, duration: commonDuration);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      key: ValueKey(_filterRevision),
      appBarActions: _buildActions(),
      onKeywordsUpdate: _onKeywordsUpdate,
      searchState: AppBarSearchState(onSearch: _onSearch),
      title: _level == null
          ? appLocalizations.logs
          : '${appLocalizations.logs} · ${activityLevel(context, _level!)}',
      floatingActionButton: ValueListenableBuilder(
        valueListenable: _logsStateNotifier,
        builder: (_, state, _) {
          final autoScrollToEnd = state.autoScrollToEnd;
          void toggleFollow() {
            _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
              autoScrollToEnd: !_logsStateNotifier.value.autoScrollToEnd,
            );
          }

          if (widget.renewal) {
            return FollowActivityButton(
              following: autoScrollToEnd,
              onTap: toggleFollow,
            );
          }
          return FadeRotationScaleBox(
            child: FloatingActionButton(
              key: ValueKey(autoScrollToEnd),
              onPressed: toggleFollow,
              child: autoScrollToEnd
                  ? const SlIcon(SurgeIcons.block)
                  : const SlIcon(SurgeIcons.verticalAlignTop),
            ),
          );
        },
      ),
      body: ValueListenableBuilder<LogsState>(
        valueListenable: _logsStateNotifier,
        builder: (context, state, _) {
          final logs = filterLogsByLevel(state, _level);
          if (logs.isEmpty) {
            if (widget.renewal) {
              return ActivityEmpty(
                page: PageLabel.logs,
                filtered: useR54
                    ? state.logs.isNotEmpty
                    : state.query.isNotEmpty ||
                          state.keywords.isNotEmpty ||
                          _level != null,
                onClear: _clearFilters,
              );
            }
            return NullStatus(
              illustration: const LogEmptyIllustration(),
              label: appLocalizations.nullTip(appLocalizations.logs),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(
              left: 16,
              right: 16,
              top: 8,
              bottom: _surfaceBottomPadding,
            ),
            child: _LogsListSurface(
              child: ScrollToEndBox(
                onCancelToEnd: () {
                  _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
                    autoScrollToEnd: false,
                  );
                },
                controller: _scrollController,
                enable: state.autoScrollToEnd,
                dataSource: logs,
                child: CommonScrollBar(
                  controller: _scrollController,
                  child: SuperListView.builder(
                    physics: const NextClampingScrollPhysics(),
                    controller: _scrollController,
                    itemBuilder: (_, index) {
                      if (index == logs.length) {
                        return const SizedBox(height: _fabListEndPadding);
                      }
                      final log = logs[index];
                      return LogItem(
                        key: ValueKey((log.dateTime, index)),
                        log: log,
                        renewal: widget.renewal,
                        showDivider: index != logs.length - 1,
                        onClick: (value) {
                          if (BetaDiagnostics.available) {
                            setState(
                              () => _level = _level == log.logLevel
                                  ? null
                                  : log.logLevel,
                            );
                            return;
                          }
                          context.commonScaffoldState?.addKeyword(
                            activityLevel(context, log.logLevel),
                          );
                        },
                      );
                    },
                    itemCount: logs.length + 1,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

List<Log> filterLogsByLevel(LogsState state, LogLevel? level) {
  if (level == null) return state.list;
  return state.list.where((log) => log.logLevel == level).toList();
}

class LogItem extends StatelessWidget {
  final Log log;
  final Function(String)? onClick;
  final bool showDivider;

  final bool renewal;

  const LogItem({
    this.renewal = useR45,
    super.key,
    required this.log,
    this.onClick,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final levelColor = log.logLevel.color(context) ?? surge.textSecondary;
    if (renewal) {
      return ActivityLogRow(
        log: log,
        onClick: onClick,
        showDivider: showDivider,
      );
    }
    return SurgePressable(
      scaleFeedback: false,
      overlayInsets: EdgeInsets.symmetric(vertical: surge.spacing.hairline),
      overlayBaseColor: surge.card,
      onTap: () {},
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SelectableText(
                  log.payload,
                  style: context.typography.techLabel.copyWith(
                    color: surge.textPrimary.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SurgePressable(
                      compact: true,
                      borderRadius: BorderRadius.circular(surge.radii.chart),
                      onTap: () {
                        if (onClick == null) return;
                        onClick!(log.logLevel.name);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: levelColor.withValues(alpha: 0.075),
                          borderRadius: BorderRadius.circular(
                            surge.radii.chart,
                          ),
                          border: Border.all(
                            color: levelColor.withValues(alpha: 0.14),
                            width: surge.spacing.hairline,
                          ),
                        ),
                        child: Text(
                          activityLevel(context, log.logLevel),
                          style: context.typography.badgeLabel.copyWith(
                            color: levelColor,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      log.dateTime,
                      style: context.typography.techLabel.copyWith(
                        color: surge.textSecondary.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (showDivider)
            const Positioned(
              left: 14,
              right: 14,
              bottom: 0,
              child: _LogsListDivider(),
            ),
        ],
      ),
    );
  }
}

class _LogsListSurface extends StatelessWidget {
  const _LogsListSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SurgeListSurface(child: child);
  }
}

class _LogsListDivider extends StatelessWidget {
  const _LogsListDivider();

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Divider(
      height: 0,
      thickness: surge.spacing.hairline,
      color: surge.separator.withValues(alpha: 0.56),
    );
  }
}

class ActivityLogRow extends StatelessWidget {
  const ActivityLogRow({
    super.key,
    required this.log,
    this.onClick,
    this.showDivider = true,
  });
  final Log log;
  final ValueChanged<String>? onClick;
  final bool showDivider;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final level = log.logLevel;
    final color = level.color(context) ?? surge.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              SurgePressable(
                compact: true,
                onTap: onClick == null ? null : () => onClick!(level.name),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .09),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      activityLevel(context, level),
                      style: context.typography.badgeLabel.copyWith(
                        color: color,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                log.dateTime,
                style: context.typography.techLabel.copyWith(
                  color: surge.textSecondary,
                ),
              ),
            ],
          ),
          SelectableText(
            log.payload,
            style: context.typography.supporting.copyWith(
              color: surge.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          if (showDivider)
            Divider(
              height: 0,
              thickness: surge.spacing.hairline,
              color: surge.separator.withValues(alpha: .42),
            ),
        ],
      ),
    );
  }
}
