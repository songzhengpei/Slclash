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
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class LogsView extends ConsumerStatefulWidget {
  const LogsView({super.key});

  // showExtend pushes this view without changing the selected navigation tab.
  static final _activeCount = ValueNotifier<int>(0);
  static ValueListenable<int> get activeCount => _activeCount;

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
    LogsView._activeCount.value++;
    _logs = ref.read(logsProvider).list;
    _scrollController = _LogsController();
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
              onPressed: _handleExport,
            ),
          ],
        ),
      ),
    ];
  }

  void _onSearch(String value) {
    _logsStateNotifier.value = _logsStateNotifier.value.copyWith(query: value);
  }

  void _onKeywordsUpdate(List<String> keywords) {
    _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
      keywords: keywords,
    );
  }

  @override
  void dispose() {
    LogsView._activeCount.value--;
    _logsStateNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _handleExport() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.safeRun<bool>(() async {
      return globalState.container.read(logsProvider.notifier).exportLogs();
    }, title: appLocalizations.exportLogs);
    if (res != true) return;
    globalState.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(text: appLocalizations.exportSuccess),
    );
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
      _logsStateNotifier.value = _logsStateNotifier.value.copyWith(logs: _logs);
    }, duration: commonDuration);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      appBarActions: _buildActions(),
      onKeywordsUpdate: _onKeywordsUpdate,
      searchState: AppBarSearchState(onSearch: _onSearch),
      title: _level == null
          ? appLocalizations.logs
          : '${appLocalizations.logs} · ${_level!.name}',
      floatingActionButton: ValueListenableBuilder(
        valueListenable: _logsStateNotifier,
        builder: (_, state, _) {
          final autoScrollToEnd = state.autoScrollToEnd;
          void toggleFollow() {
            _logsStateNotifier.value = _logsStateNotifier.value.copyWith(
              autoScrollToEnd: !_logsStateNotifier.value.autoScrollToEnd,
            );
          }

          return FollowActivityButton(
            following: autoScrollToEnd,
            onTap: toggleFollow,
          );
        },
      ),
      body: ValueListenableBuilder<LogsState>(
        valueListenable: _logsStateNotifier,
        builder: (context, state, _) {
          final logs = filterLogsByLevel(state, _level);
          if (logs.isEmpty) {
            return ActivityEmpty(
              page: PageLabel.logs,
              filtered: state.logs.isNotEmpty,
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
                        key: ValueKey((index, log)),
                        log: log,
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
                          context.commonScaffoldState?.addKeyword(value);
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

// Start the first layout at the live end instead of animating through a
// 500-row buffer. Later attaches (e.g. clearing a filter) and new entries
// keep ScrollToEndBox's existing pause/follow behavior.
class _LogsController extends ScrollController {
  bool _first = true;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    if (!_first) {
      return super.createScrollPosition(physics, context, oldPosition);
    }
    _first = false;
    return _LogsPosition(physics: physics, context: context);
  }
}

class _LogsPosition extends ScrollPositionWithSingleContext {
  _LogsPosition({required super.physics, required super.context});
  bool _initial = true;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (_initial) {
      _initial = false;
      if (pixels != maxScrollExtent) {
        // One correction only. SuperListView anchors newly measured tail rows.
        correctBy(maxScrollExtent - pixels);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

List<Log> filterLogsByLevel(LogsState state, LogLevel? level) {
  if (level == null && state.query.isEmpty && state.keywords.isEmpty) {
    return state.logs;
  }
  if (level == null) return state.list;
  return state.list.where((log) => log.logLevel == level).toList();
}

class LogItem extends StatelessWidget {
  final Log log;
  final Function(String)? onClick;
  final bool showDivider;

  const LogItem({
    super.key,
    required this.log,
    this.onClick,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return ActivityLogRow(log: log, onClick: onClick, showDivider: showDivider);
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
                      level.name,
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
