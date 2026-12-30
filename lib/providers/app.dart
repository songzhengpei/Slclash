import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/app.g.dart';

@riverpod
class RealTunEnable extends _$RealTunEnable with AutoDisposeNotifierMixin {
  @override
  bool build() {
    return false;
  }
}

@Riverpod(keepAlive: true)
class Logs extends _$Logs with AutoDisposeNotifierMixin {
  static const _batchInterval = Duration(seconds: 1);
  static const _maxBatchSize = 100;

  final List<Log> _pendingLogs = [];
  Timer? _flushTimer;
  int _droppedLogs = 0;

  @override
  FixedList<Log> build() {
    ref.onDispose(() {
      _flushTimer?.cancel();
      _flushTimer = null;
      _pendingLogs.clear();
    });
    return FixedList(0);
  }

  void add(Log value) {
    addAll([value]);
  }

  void addAll(Iterable<Log> values) {
    if (!ref.mounted) {
      return;
    }
    for (final value in values) {
      if (_pendingLogs.length >= _maxBatchSize) {
        _droppedLogs++;
        continue;
      }
      _pendingLogs.add(value);
    }
    if (_pendingLogs.isNotEmpty) {
      _flushTimer ??= Timer(_batchInterval, _flushLogs);
    }
  }

  void _flushLogs() {
    _flushTimer = null;
    if (_pendingLogs.isEmpty || !ref.mounted) {
      return;
    }
    final batch = List<Log>.of(_pendingLogs);
    _pendingLogs.clear();
    value = state.copyWith()..addAll(batch);
  }

  int get droppedLogs => _droppedLogs;

  void flushNow() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _flushLogs();
  }

  Future<bool> exportLogs() async {
    _flushTimer?.cancel();
    _flushLogs();
    final logString = await encodeLogsTask(value.list);
    final tempFilePath = await appPath.tempFilePath;
    final file = File(tempFilePath);
    try {
      await file.safeWriteAsString(logString);
      final saved =
          await picker.saveFileWithPath(utils.logFile, tempFilePath) != null;
      return saved;
    } finally {
      await file.safeDelete();
    }
  }
}

@Riverpod(keepAlive: true)
class Requests extends _$Requests with AutoDisposeNotifierMixin {
  static const _batchInterval = Duration(seconds: 1);
  static const _maxBatchSize = 50;

  final List<TrackerInfo> _pendingRequests = [];
  Timer? _flushTimer;
  int _droppedRequests = 0;

  @override
  FixedList<TrackerInfo> build() {
    ref.onDispose(() {
      _flushTimer?.cancel();
      _flushTimer = null;
      _pendingRequests.clear();
    });
    return FixedList(0);
  }

  void addRequest(TrackerInfo value) {
    addRequests([value]);
  }

  void addRequests(Iterable<TrackerInfo> values) {
    if (!ref.mounted) {
      return;
    }
    for (final value in values) {
      if (_pendingRequests.length >= _maxBatchSize) {
        _droppedRequests++;
        continue;
      }
      _pendingRequests.add(value);
    }
    if (_pendingRequests.isNotEmpty) {
      _flushTimer ??= Timer(_batchInterval, _flushRequests);
    }
  }

  void _flushRequests() {
    _flushTimer = null;
    if (_pendingRequests.isEmpty || !ref.mounted) {
      return;
    }
    final batch = List<TrackerInfo>.of(_pendingRequests);
    _pendingRequests.clear();
    appendNew(batch);
  }

  // Native batches and live connection snapshots may describe the same request.
  void appendNew(Iterable<TrackerInfo> items) {
    final known = {for (final item in state.list) item.id};
    final fresh = items.where((item) => known.add(item.id)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    if (fresh.isNotEmpty) {
      value = state.copyWith()..addAll(fresh);
    }
  }

  int get droppedRequests => _droppedRequests;

  void flushNow() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _flushRequests();
  }
}

@Riverpod(keepAlive: true)
class Providers extends _$Providers with AutoDisposeNotifierMixin {
  @override
  List<ExternalProvider> build() {
    return [];
  }

  void setProvider(ExternalProvider? provider) {
    if (provider == null) return;
    final index = value.indexWhere(
      (item) => item.name == provider.name && item.type == provider.type,
    );
    if (index == -1) return;
    final newState = List<ExternalProvider>.from(value)..[index] = provider;
    value = newState;
  }

  void clear() {
    value = [];
  }

  Future<void> syncProviders() async {
    value = await coreController.getExternalProviders();
  }
}

@Riverpod(keepAlive: true)
class Packages extends _$Packages with AutoDisposeNotifierMixin {
  @override
  List<Package> build() {
    return [];
  }
}

@Riverpod(keepAlive: true)
class SystemBrightness extends _$SystemBrightness
    with AutoDisposeNotifierMixin {
  @override
  Brightness build() {
    return Brightness.dark;
  }
}

@Riverpod(keepAlive: true)
class Traffics extends _$Traffics with AutoDisposeNotifierMixin {
  @override
  FixedList<Traffic> build() {
    return FixedList(0);
  }

  void addTraffic(Traffic value) {
    this.value = state.copyWith()..add(value);
  }

  void clear() {
    value = FixedList(state.maxLength);
  }
}

@Riverpod(keepAlive: true)
class TotalTraffic extends _$TotalTraffic with AutoDisposeNotifierMixin {
  @override
  Traffic build() {
    return const Traffic();
  }
}

@Riverpod(keepAlive: true)
class LocalIp extends _$LocalIp with AutoDisposeNotifierMixin {
  @override
  String? build() {
    return null;
  }
}

@Riverpod(keepAlive: true)
class RunTime extends _$RunTime with AutoDisposeNotifierMixin {
  @override
  int? build() {
    return null;
  }
}

@Riverpod(keepAlive: true)
class ViewSize extends _$ViewSize with AutoDisposeNotifierMixin {
  @override
  Size build() {
    return Size.zero;
  }
}

@Riverpod(keepAlive: true)
class SideWidth extends _$SideWidth with AutoDisposeNotifierMixin {
  @override
  double build() {
    return 0;
  }
}

@Riverpod(keepAlive: true)
double viewWidth(Ref ref) {
  return ref.watch(viewSizeProvider).width;
}

@Riverpod(keepAlive: true)
ViewMode viewMode(Ref ref) {
  return utils.getViewMode(ref.watch(viewWidthProvider));
}

@Riverpod(keepAlive: true)
bool isMobileView(Ref ref) {
  return ref.watch(viewModeProvider) == ViewMode.mobile;
}

@Riverpod(keepAlive: true)
class Init extends _$Init with AutoDisposeNotifierMixin {
  @override
  bool build() {
    return false;
  }
}

@Riverpod(keepAlive: true)
class CurrentPageLabel extends _$CurrentPageLabel
    with AutoDisposeNotifierMixin {
  @override
  PageLabel build() {
    return PageLabel.dashboard;
  }

  void toPage(PageLabel pageLabel) {
    value = pageLabel;
  }

  void toProfiles() {
    toPage(PageLabel.profiles);
  }
}

@Riverpod(keepAlive: true)
class SortNum extends _$SortNum with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }

  int add() => state++;
}

@Riverpod(keepAlive: true)
class CheckIpNum extends _$CheckIpNum with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }

  int add() => state++;
}

@Riverpod(keepAlive: true)
class BackBlock extends _$BackBlock with AutoDisposeNotifierMixin {
  int _count = 0;

  @override
  bool build() {
    _count = 0;
    return false;
  }

  void backBlock() {
    if (!ref.mounted) return;
    _count++;
    value = _count > 0;
  }

  void unBackBlock() {
    if (!ref.mounted) return;
    if (_count > 0) {
      _count--;
    }
    value = _count > 0;
  }
}

@Riverpod(keepAlive: true)
class Version extends _$Version with AutoDisposeNotifierMixin {
  @override
  int build() {
    return 0;
  }
}

@Riverpod(keepAlive: true)
class Groups extends _$Groups with AutoDisposeNotifierMixin {
  @override
  List<Group> build() {
    return [];
  }
}

@Riverpod(keepAlive: true)
class DelayDataSource extends _$DelayDataSource with AutoDisposeNotifierMixin {
  @override
  DelayMap build() {
    return {};
  }

  void clear() {
    state = {};
  }

  void setDelay(Delay delay) {
    if (state[delay.url]?[delay.name] != delay.value) {
      final DelayMap newDelayMap = Map.from(state);
      newDelayMap[delay.url] = <String, int?>{
        ...?newDelayMap[delay.url],
        delay.name: delay.value,
      };
      value = newDelayMap;
    }
  }
}

@Riverpod(keepAlive: true)
class SystemUiOverlayStyleState extends _$SystemUiOverlayStyleState
    with AutoDisposeNotifierMixin {
  @override
  SystemUiOverlayStyle build() {
    return const SystemUiOverlayStyle();
  }
}

@Riverpod(name: 'coreStatusProvider', keepAlive: true)
class _CoreStatus extends _$CoreStatus with AutoDisposeNotifierMixin {
  @override
  CoreStatus build() {
    return CoreStatus.disconnected;
  }
}

/// Tracks whether the app is in the foreground (resumed).
@Riverpod(keepAlive: true)
class AppForeground extends _$AppForeground with AutoDisposeNotifierMixin {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}

/// Last connectivity results reported by connectivity_plus.
@Riverpod(keepAlive: true)
class ConnectivityResults extends _$ConnectivityResults
    with AutoDisposeNotifierMixin {
  @override
  List<ConnectivityResult> build() => const [];

  void set(List<ConnectivityResult> value) {
    state = List.unmodifiable(value);
  }
}

/// Tracks the last time the user interacted with the app (touch/mouse).
@Riverpod(keepAlive: true)
class LastUserInteractionAt extends _$LastUserInteractionAt
    with AutoDisposeNotifierMixin {
  @override
  DateTime? build() => null;

  void touch() => state = DateTime.now();
}

/// Whether UI auto-refresh tasks should be active.
/// Derived: foreground is the primary gate.
@Riverpod(keepAlive: true)
class UiAutoRefreshEnabled extends _$UiAutoRefreshEnabled
    with AutoDisposeNotifierMixin {
  @override
  bool build() {
    final isForeground = ref.watch(appForegroundProvider);
    return isForeground;
  }
}

/// Tracks the profile ID selected in the media check page for
/// background health observation. Persisted to preferences so the
/// scheduler can continue observing even after the page is closed.
@Riverpod(keepAlive: true)
class MediaCheckSelectedProfileId extends _$MediaCheckSelectedProfileId
    with AutoDisposeNotifierMixin {
  static const _key = 'media-check-selected-profile-id';
  late Future<bool> _initialLoad;
  int _revision = 0;
  int get revision => _revision;

  @override
  int? build() {
    _initialLoad = _load();
    return null;
  }

  // Null means no preference only after a successful read. A user selection
  // made while the read is pending always wins, including on a read failure.
  Future<bool> ensureLoaded() async {
    final owner = ref;
    final loaded = state != null || await _initialLoad;
    return owner.mounted && (loaded || state != null);
  }

  Future<bool> _load() async {
    final owner = ref;
    try {
      if (!await preferences.isInit || !owner.mounted) return false;
      final id = await preferences.getInt(_key);
      if (!owner.mounted) return false;
      if (id != null && state == null) state = id;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> select(int profileId) async {
    if (state != profileId) _revision++;
    state = profileId;
    await preferences.setInt(_key, profileId);
  }
}

@riverpod
class Query extends _$Query with AutoDisposeNotifierMixin {
  static const _proxyDebounceDuration = Duration(milliseconds: 200);

  late QueryTag _tag;
  Timer? _debounceTimer;

  @override
  String build(QueryTag tag) {
    _tag = tag;
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _debounceTimer = null;
    });
    return '';
  }

  @override
  set value(String value) {
    if (_tag != QueryTag.proxies || value.isEmpty) {
      _debounceTimer?.cancel();
      _debounceTimer = null;
      super.value = value;
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_proxyDebounceDuration, () {
      if (!ref.mounted) return;
      super.value = value;
      _debounceTimer = null;
    });
  }
}

@Riverpod(keepAlive: true)
class Loading extends _$Loading with AutoDisposeNotifierMixin {
  DateTime? _start;
  Timer? _timer;
  int _activeCount = 0;

  @override
  bool build(LoadingTag tag) {
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
      _activeCount = 0;
    });
    return false;
  }

  void start() {
    _activeCount++;
    _timer?.cancel();
    _timer = null;
    _start ??= DateTime.now();
    value = true;
  }

  Future<void> stop() async {
    if (_activeCount > 0) {
      _activeCount--;
    }
    if (_activeCount > 0) {
      return;
    }
    if (_start == null) {
      value = false;
      return;
    }
    final startedAt = _start!;
    final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
    const minDuration = 1000;
    if (elapsed >= minDuration) {
      _start = null;
      value = false;
      return;
    }
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: minDuration - elapsed), () {
      _timer = null;
      if (!ref.mounted || _activeCount > 0 || _start != startedAt) {
        return;
      }
      _start = null;
      value = false;
    });
  }
}

@riverpod
class Items extends _$Items with AutoDisposeNotifierMixin {
  @override
  Set<dynamic> build(String key) {
    return {};
  }
}

@riverpod
class Item extends _$Item with AutoDisposeNotifierMixin {
  @override
  dynamic build(String key) {
    return null;
  }
}

@riverpod
class IsUpdating extends _$IsUpdating with AutoDisposeNotifierMixin {
  @override
  bool build(String name) {
    return false;
  }
}

@Riverpod(keepAlive: true)
class NetworkDetection extends _$NetworkDetection
    with AutoDisposeNotifierMixin {
  static const _timeoutDisplayDelay = Duration(seconds: 2);
  static const _hardTimeout = Duration(seconds: 13);

  bool? _preIsStart;
  bool _pendingForce = false;
  CancelToken? _cancelToken;
  Timer? _timeoutTimer;
  Timer? _loadingWatchdog;
  int _checkVersion = 0;

  @override
  NetworkDetectionState build() {
    ref.onDispose(() {
      _pendingForce = false;
      _resetCheckSession(null);
    });
    return const NetworkDetectionState(
      isLoading: false,
      ipInfo: null,
      hasChecked: false,
    );
  }

  void startCheck({bool force = false}) {
    _pendingForce = _pendingForce || force;
    if (force) {
      _resetCheckSession(null);
      if (ref.mounted && ref.read(initProvider)) {
        state = state.copyWith(isLoading: true);
      }
    }
    debouncer.call(FunctionTag.checkIp, () {
      final effectiveForce = _pendingForce;
      _pendingForce = false;
      if (ref.mounted) _checkIp(force: effectiveForce);
    }, duration: commonDuration);
  }

  Future<void> _checkIp({required bool force}) async {
    final isInit = ref.read(initProvider);
    if (!isInit) {
      if (state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
      return;
    }
    final isStart = ref.read(isStartProvider);
    if (!force && !isStart && _preIsStart == false && state.ipInfo != null) {
      if (state.isLoading) {
        state = state.copyWith(isLoading: false);
      }
      return;
    }
    final cancelToken = CancelToken();
    final version = _resetCheckSession(cancelToken);
    commonPrint.log('checkIp start');
    state = state.copyWith(isLoading: true);
    _preIsStart = isStart;
    _startLoadingWatchdog(version, cancelToken);
    try {
      final res = await request.checkIp(cancelToken: cancelToken);
      commonPrint.log(
        res.isError
            ? 'checkIp cancelled'
            : res.data == null
            ? 'checkIp failed'
            : 'checkIp succeeded',
        logLevel: !res.isError && res.data == null
            ? LogLevel.warning
            : LogLevel.info,
      );

      if (!ref.mounted ||
          version != _checkVersion ||
          cancelToken != _cancelToken) {
        return;
      }
      final ipInfo = res.data;
      if (ipInfo == null) {
        _delayTimeoutDisplay(version);
        return;
      }
      _stopLoadingWatchdog();
      state = state.copyWith(
        isLoading: false,
        ipInfo: ipInfo,
        hasChecked: true,
      );
    } catch (e) {
      if (!ref.mounted ||
          version != _checkVersion ||
          cancelToken != _cancelToken) {
        return;
      }
      _delayTimeoutDisplay(version);
    }
  }

  int _resetCheckSession(CancelToken? cancelToken) {
    _cancelTimeoutTimer();
    _stopLoadingWatchdog();
    final version = ++_checkVersion;
    final previousCancelToken = _cancelToken;
    _cancelToken = cancelToken;
    previousCancelToken?.cancel();
    return version;
  }

  void _startLoadingWatchdog(int version, CancelToken cancelToken) {
    _stopLoadingWatchdog();
    _loadingWatchdog = Timer(_hardTimeout, () {
      _loadingWatchdog = null;
      if (!ref.mounted || version != _checkVersion) return;
      commonPrint.log('checkIp watchdog: hard timeout reached');
      cancelToken.cancel('network detection hard timeout');
      _cancelTimeoutTimer();
      state = state.copyWith(
        isLoading: false,
        ipInfo: null,
        hasChecked: true,
      );
    });
  }

  void _stopLoadingWatchdog() {
    _loadingWatchdog?.cancel();
    _loadingWatchdog = null;
  }

  void _delayTimeoutDisplay(int version) {
    _stopLoadingWatchdog();
    _cancelTimeoutTimer();
    _timeoutTimer = Timer(_timeoutDisplayDelay, () {
      _timeoutTimer = null;
      if (!ref.mounted || version != _checkVersion) {
        return;
      }
      state = state.copyWith(isLoading: false, ipInfo: null, hasChecked: true);
    });
  }

  void _cancelTimeoutTimer() {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
  }
}

List<Override> buildAppStateOverrides(AppState appState) {
  return [
    initProvider.overrideWithBuild((_, _) => appState.isInit),
    backBlockProvider.overrideWithBuild((_, _) => appState.backBlock),
    currentPageLabelProvider.overrideWithBuild((_, _) => appState.pageLabel),
    packagesProvider.overrideWithBuild((_, _) => appState.packages),
    sortNumProvider.overrideWithBuild((_, _) => appState.sortNum),
    viewSizeProvider.overrideWithBuild((_, _) => appState.viewSize),
    sideWidthProvider.overrideWithBuild((_, _) => appState.sideWidth),
    delayDataSourceProvider.overrideWithBuild((_, _) => appState.delayMap),
    groupsProvider.overrideWithBuild((_, _) => appState.groups),
    checkIpNumProvider.overrideWithBuild((_, _) => appState.checkIpNum),
    systemBrightnessProvider.overrideWithBuild((_, _) => appState.brightness),
    runTimeProvider.overrideWithBuild((_, _) => appState.runTime),
    providersProvider.overrideWithBuild((_, _) => appState.providers),
    localIpProvider.overrideWithBuild((_, _) => appState.localIp),
    requestsProvider.overrideWithBuild((_, _) => appState.requests),
    versionProvider.overrideWithBuild((_, _) => appState.version),
    logsProvider.overrideWithBuild((_, _) => appState.logs),
    trafficsProvider.overrideWithBuild((_, _) => appState.traffics),
    totalTrafficProvider.overrideWithBuild((_, _) => appState.totalTraffic),
    realTunEnableProvider.overrideWithBuild((_, _) => appState.realTunEnable),
    systemUiOverlayStyleStateProvider.overrideWithBuild(
      (_, _) => appState.systemUiOverlayStyle,
    ),
    coreStatusProvider.overrideWithBuild((_, _) => appState.coreStatus),
  ];
}

@Riverpod(keepAlive: true)
class LastGroupsRefreshAt extends _$LastGroupsRefreshAt {
  @override
  DateTime? build() => null;
  void update() => state = DateTime.now();
}
