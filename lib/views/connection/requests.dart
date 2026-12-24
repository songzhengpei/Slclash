import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import 'item.dart';

final requestSnapshotProvider = Provider(
  (ref) => coreController.getConnections,
);

class RequestsView extends ConsumerStatefulWidget {
  const RequestsView({super.key});

  // showExtend pushes this view without changing the selected navigation tab.
  static final _activeCount = ValueNotifier<int>(0);
  static ValueListenable<int> get activeCount => _activeCount;

  @override
  ConsumerState<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends ConsumerState<RequestsView> {
  static const _surfaceBottomPadding = 8.0;
  static const _fabListEndPadding = 88.0;

  final _requestsStateNotifier = ValueNotifier<TrackerInfosState>(
    const TrackerInfosState(),
  );
  Timer? _timer;
  bool _inFlight = false;
  Set<String> _activeIds = {};
  late final ScrollController _scrollController;

  void _onSearch(String value) {
    _requestsStateNotifier.value = _requestsStateNotifier.value.copyWith(
      query: value,
    );
  }

  void _onKeywordsUpdate(List<String> keywords) {
    _requestsStateNotifier.value = _requestsStateNotifier.value.copyWith(
      keywords: keywords,
    );
  }

  @override
  void initState() {
    super.initState();
    RequestsView._activeCount.value++;
    _scrollController = ScrollController();
    _requestsStateNotifier.value = _requestsStateNotifier.value.copyWith(
      trackerInfos: ref.read(requestsProvider).list,
    );
    ref.listenManual(requestsProvider, (_, next) {
      _requestsStateNotifier.value = _requestsStateNotifier.value.copyWith(
        trackerInfos: next.list,
      );
    });
    ref.listenManual(appForegroundProvider, (_, _) => _syncSampling());
    ref.listenManual(isStartProvider, (_, _) => _syncSampling());
    ref.listenManual(suspendProvider, (_, _) => _syncSampling());
    _syncSampling();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    RequestsView._activeCount.value--;
    _requestsStateNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // The Android core exposes active trackers but does not emit request events.
  // Reading them must not restart the VPN listeners or close existing sockets.
  void _syncSampling() {
    if (!ref.read(appForegroundProvider) ||
        !ref.read(isStartProvider) ||
        ref.read(suspendProvider)) {
      _timer?.cancel();
      _timer = null;
      _activeIds.clear();
      return;
    }
    if (_timer != null) return;
    _timer = Timer.periodic(commonDuration, _sample);
    unawaited(_sample(_timer!));
  }

  Future<void> _sample(Timer owner) async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      final items = await ref.read(requestSnapshotProvider)();
      if (!mounted || owner != _timer) return;
      // Do not reinsert long-lived connections after bounded history evicts them.
      final fresh = items.where((item) => !_activeIds.contains(item.id));
      if (fresh.isNotEmpty) {
        ref.read(requestsProvider.notifier).appendNew(fresh);
      }
      _activeIds = {for (final item in items) item.id};
    } catch (e) {
      if (mounted && owner == _timer) {
        commonPrint.log(
          'Read request snapshot failed: $e',
          logLevel: LogLevel.warning,
        );
      }
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonScaffold(
      title: appLocalizations.requests,
      appBarActions: const [],
      searchState: AppBarSearchState(onSearch: _onSearch),
      onKeywordsUpdate: _onKeywordsUpdate,
      floatingActionButton: ValueListenableBuilder(
        valueListenable: _requestsStateNotifier,
        builder: (_, state, _) {
          final autoScrollToEnd = state.autoScrollToEnd;
          void toggleFollow() {
            _requestsStateNotifier.value = _requestsStateNotifier.value
                .copyWith(
                  autoScrollToEnd:
                      !_requestsStateNotifier.value.autoScrollToEnd,
                );
          }

          return FollowActivityButton(
            following: autoScrollToEnd,
            onTap: toggleFollow,
          );
        },
      ),
      body: ValueListenableBuilder<TrackerInfosState>(
        valueListenable: _requestsStateNotifier,
        builder: (context, state, _) {
          final requests = state.list;
          if (requests.isEmpty) {
            return ActivityEmpty(
              page: PageLabel.requests,
              filtered: state.trackerInfos.isNotEmpty,
              label: appLocalizations.nullTip(appLocalizations.requests),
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
              child: CommonScrollBar(
                trackVisibility: false,
                controller: _scrollController,
                child: ScrollToEndBox(
                  controller: _scrollController,
                  dataSource: requests,
                  enable: state.autoScrollToEnd,
                  onCancelToEnd: () {
                    _requestsStateNotifier.value = _requestsStateNotifier.value
                        .copyWith(autoScrollToEnd: false);
                  },
                  child: SuperListView.builder(
                    physics: const NextClampingScrollPhysics(),
                    controller: _scrollController,
                    itemBuilder: (_, index) {
                      if (index == requests.length) {
                        return const SizedBox(height: _fabListEndPadding);
                      }
                      final trackerInfo = requests[index];
                      return TrackerInfoItem(
                        key: Key(trackerInfo.id),
                        trackerInfo: trackerInfo,
                        showDivider: index != requests.length - 1,
                        onClickKeyword: (value) {
                          context.commonScaffoldState?.addKeyword(value);
                        },
                        detailTitle: appLocalizations.details(
                          appLocalizations.request,
                        ),
                      );
                    },
                    itemCount: requests.length + 1,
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
