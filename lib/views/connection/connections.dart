import 'package:fl_clash/common/ui_renewal.dart';
import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import 'item.dart';

@visibleForTesting
bool shouldRefreshConnectionsView({
  required bool appForeground,
  required bool isStart,
  required bool isSuspended,
  required PageLabel currentPageLabel,
  required bool isMobileView,
}) {
  return appForeground &&
      isStart &&
      !isSuspended &&
      (currentPageLabel == PageLabel.connections ||
          (isMobileView && currentPageLabel == PageLabel.tools));
}

typedef ConnectionSession = ({
  int lifecycle,
  int? profile,
  String? scope,
  int epoch,
});

bool mayDisconnectAll({
  required bool? confirmed,
  required bool active,
  required ConnectionSession selected,
  required ConnectionSession current,
}) => confirmed == true && active && selected == current;

class ConnectionsView extends ConsumerStatefulWidget {
  const ConnectionsView({super.key});

  @override
  ConsumerState<ConnectionsView> createState() => _ConnectionsViewState();
}

class _ConnectionsViewState extends ConsumerState<ConnectionsView> {
  static const _refreshInterval = Duration(seconds: 1);
  static const _surfaceBottomPadding = 8.0;

  final _connectionsStateNotifier = ValueNotifier<TrackerInfosState>(
    const TrackerInfosState(),
  );
  final ScrollController _scrollController = ScrollController();

  Timer? _timer;
  bool _isUpdating = false;

  bool _disconnecting = false;
  bool _refreshPending = false;
  int _epoch = 0;
  ConnectionSession? _snapshot;

  ConnectionSession get _session => (
    lifecycle: ref.read(setupActionProvider.notifier).lifecycleGeneration,
    profile: ref.read(currentProfileIdProvider),
    scope: ref.read(activeScopeProvider),
    epoch: _epoch,
  );

  void _invalidate() {
    _epoch++;
    _snapshot = null;
    _connectionsStateNotifier.value = _connectionsStateNotifier.value.copyWith(
      trackerInfos: const [],
    );
  }

  void _resync() {
    _invalidate();
    _timer?.cancel();
    _timer = null;
    _syncRefreshTimer();
  }

  List<SlAppBarAction> _buildActions() {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final title = zh ? '断开全部连接' : 'Disconnect all connections';
    return [
      SlAppBarOverflowAction(
        tooltip: context.appLocalizations.more,
        popup: CommonPopupMenu(
          items: [
            PopupMenuItemData(
              icon: SurgeIcons.deleteAll,
              label: title,
              onPressed: () async {
                if (_disconnecting || !mounted) return;
                final session = _snapshot;
                if (!_shouldRefresh ||
                    session == null ||
                    session != _session ||
                    _connectionsStateNotifier.value.trackerInfos.isEmpty) {
                  return;
                }
                _disconnecting = true;
                try {
                  final confirmed = await globalState.showMessage(
                    title: title,
                    confirmText: zh ? '全部断开' : 'Disconnect all',
                    message: TextSpan(
                      text: zh
                          ? '包括筛选隐藏的连接。应用可能会自动重连。'
                          : 'This includes connections hidden by filters. Apps may reconnect automatically.',
                    ),
                    danger: true,
                  );
                  if (!mounted ||
                      !mayDisconnectAll(
                        confirmed: confirmed,
                        active: _shouldRefresh,
                        selected: session,
                        current: _session,
                      )) {
                    return;
                  }
                  final ok = await coreController.closeConnections();
                  if (!mounted || session != _session) return;
                  if (!ok) {
                    context.showNotifier(
                      zh
                          ? '无法确认是否已全部断开'
                          : 'Could not confirm all connections closed',
                    );
                  }
                  await _updateConnections(force: true);
                } catch (_) {
                  if (mounted && session == _session) {
                    context.showNotifier(
                      zh ? '断开失败，请重试' : 'Failed to disconnect. Try again.',
                    );
                  }
                } finally {
                  _disconnecting = false;
                }
              },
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
      _connectionsStateNotifier.value = _connectionsStateNotifier.value
          .copyWith(query: '', keywords: const []);
    });
  }

  void _onSearch(String value) {
    _connectionsStateNotifier.value = _connectionsStateNotifier.value.copyWith(
      query: value,
    );
  }

  void _onKeywordsUpdate(List<String> keywords) {
    if (!mounted) return;
    _connectionsStateNotifier.value = _connectionsStateNotifier.value.copyWith(
      keywords: keywords,
    );
  }

  bool get _shouldRefresh {
    return shouldRefreshConnectionsView(
      appForeground: ref.read(appForegroundProvider),
      isStart: ref.read(isStartProvider),
      isSuspended: ref.read(suspendProvider),
      currentPageLabel: ref.read(currentPageLabelProvider),
      isMobileView: ref.read(isMobileViewProvider),
    );
  }

  Future<void> _ensureRuntimeListener() async {
    if (!ref.read(isStartProvider) || ref.read(suspendProvider)) {
      return;
    }
    try {
      await coreController.startListener();
    } catch (_) {
      commonPrint.log(
        'start listener for connections failed',
        logLevel: LogLevel.warning,
      );
    }
  }

  void _syncRefreshTimer() {
    if (!_shouldRefresh) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    unawaited(_ensureRuntimeListener());
    unawaited(_updateConnections());
    _timer = Timer.periodic(_refreshInterval, (_) {
      if (!_shouldRefresh) {
        _syncRefreshTimer();
        return;
      }
      unawaited(_updateConnections());
    });
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(currentProfileIdProvider, (_, _) => _resync());
    ref.listenManual(activeScopeProvider, (_, _) => _resync());
    ref.listenManual(appForegroundProvider, (prev, next) {
      if (prev != next) _resync();
    });
    ref.listenManual(currentPageLabelProvider, (prev, next) {
      if (prev != next) _resync();
    });
    ref.listenManual(isStartProvider, (prev, next) {
      if (prev != next) _resync();
    });
    ref.listenManual(isMobileViewProvider, (prev, next) {
      if (prev != next) _resync();
    });
    ref.listenManual(suspendProvider, (prev, next) {
      if (prev != next) _resync();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncRefreshTimer();
      }
    });
  }

  Future<void> _updateConnections({bool force = false}) async {
    if (!mounted || !_shouldRefresh) return;
    final session = _session;
    if (_isUpdating) {
      if (force) _refreshPending = true;
      return;
    }
    if (_snapshot != null && _snapshot != session) {
      _invalidate();
      return;
    }
    _isUpdating = true;
    final List<TrackerInfo> trackerInfos;
    try {
      trackerInfos = await coreController.getConnections();
    } catch (_) {
      if (mounted && session == _session) _invalidate();
      commonPrint.log('update connections failed', logLevel: LogLevel.warning);
      return;
    } finally {
      _isUpdating = false;
      if (mounted && _refreshPending) {
        _refreshPending = false;
        unawaited(_updateConnections(force: true));
      }
    }
    if (!mounted || !_shouldRefresh || session != _session) return;
    _snapshot = session;
    _connectionsStateNotifier.value = _connectionsStateNotifier.value.copyWith(
      trackerInfos: trackerInfos,
    );
  }

  Future<void> _disconnectConnection(String id) async {
    final session = _snapshot;
    if (_disconnecting ||
        !_shouldRefresh ||
        session == null ||
        session != _session ||
        !_connectionsStateNotifier.value.trackerInfos.any(
          (row) => row.id == id,
        )) {
      return;
    }
    try {
      await coreController.closeConnection(id);
      if (mounted && session == _session) await _updateConnections(force: true);
    } catch (_) {
      if (mounted && session == _session) {
        context.showNotifier(
          Localizations.localeOf(context).languageCode == 'zh'
              ? '断开失败，请重试'
              : 'Failed to disconnect. Try again.',
        );
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _connectionsStateNotifier.dispose();
    _scrollController.dispose();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      key: ValueKey(_filterRevision),
      title: appLocalizations.connections,
      onKeywordsUpdate: _onKeywordsUpdate,
      searchState: AppBarSearchState(onSearch: _onSearch),
      appBarActions: _buildActions(),
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _connectionsStateNotifier,
        builder: (context, state, _) {
          final connections = state.list;
          if (connections.isEmpty) {
            if (useR45) {
              return ActivityEmpty(
                page: PageLabel.connections,
                filtered: useR54
                    ? state.trackerInfos.isNotEmpty
                    : state.query.isNotEmpty || state.keywords.isNotEmpty,
                onClear: _clearFilters,
              );
            }
            return NullStatus(
              label: appLocalizations.nullTip(appLocalizations.connections),
              illustration: const ConnectionEmptyIllustration(),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(
              left: 16,
              right: 16,
              top: 8,
              bottom: _surfaceBottomPadding,
            ),
            child: SoftOsListSurface(
              child: SuperListView.builder(
                controller: _scrollController,
                itemBuilder: (context, index) {
                  final trackerInfo = connections[index];
                  return TrackerInfoItem(
                    key: Key(trackerInfo.id),
                    trackerInfo: trackerInfo,
                    showDivider: index != connections.length - 1,
                    onClickKeyword: (value) {
                      context.commonScaffoldState?.addKeyword(value);
                    },
                    trailing: SoftOsIconButton(
                      icon: SurgeIcons.close,
                      onPressed: () {
                        _disconnectConnection(trackerInfo.id);
                      },
                      visualSize: 30,
                      tapSize: 44,
                      iconSize: 15,
                    ),
                    detailTitle: appLocalizations.details(
                      appLocalizations.connection,
                    ),
                  );
                },
                itemCount: connections.length,
              ),
            ),
          );
        },
      ),
    );
  }
}
