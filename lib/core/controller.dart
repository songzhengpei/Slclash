import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart';

class TrafficSnapshot {
  const TrafficSnapshot({
    this.traffic = const Traffic(),
    this.totalTraffic = const Traffic(),
  });

  final Traffic traffic;
  final Traffic totalTraffic;

  factory TrafficSnapshot.fromJson(Map<String, dynamic> json) {
    return TrafficSnapshot(
      traffic: Traffic(
        up: json['up'] as num? ?? 0,
        down: json['down'] as num? ?? 0,
      ),
      totalTraffic: Traffic(
        up: json['totalUp'] as num? ?? 0,
        down: json['totalDown'] as num? ?? 0,
      ),
    );
  }
}

class CoreController {
  static CoreController? _instance;
  late CoreHandlerInterface _interface;

  CoreController._internal() {
    _interface = coreLib!;
  }

  @visibleForTesting
  CoreController.test(this._interface);

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory CoreController() {
    _instance ??= CoreController._internal();
    return _instance!;
  }

  bool get isCompleted => _interface.completer.isCompleted;

  Future<String> preload() {
    return _interface.preload();
  }

  static Future<void> initGeo() async {
    final homePath = await appPath.homeDirPath;
    final homeDir = Directory(homePath);
    final isExists = await homeDir.exists();
    if (!isExists) {
      await homeDir.create(recursive: true);
    }
    const geoFileNameList = [MMDB, GEOIP, GEOSITE, ASN];
    try {
      for (final geoFileName in geoFileNameList) {
        final geoFile = File(join(homePath, geoFileName));
        final isExists = await geoFile.exists();
        if (isExists) {
          continue;
        }
        final data = await rootBundle.load('assets/data/$geoFileName');
        final List<int> bytes = data.buffer.asUint8List();
        await geoFile.writeAsBytes(bytes, flush: true);
      }
    } catch (e) {
      commonPrint.log(
        'Failed to initialize geo data: $e',
        logLevel: LogLevel.error,
      );
      rethrow;
    }
  }

  Future<bool> init(int version) async {
    await initGeo();
    final homeDirPath = await appPath.homeDirPath;
    return _interface.init(InitParams(homeDir: homeDirPath, version: version));
  }

  Future<void> shutdown(bool isUser) async {
    await _interface.shutdown(isUser);
  }

  FutureOr<bool> get isInit => _interface.isInit;

  Future<String> validateConfig(String path) async {
    final res = await _interface.validateConfig(path);
    return res;
  }

  Future<String> validateConfigWithData(String data) async {
    final path = '${await appPath.tempFilePath}.${DateTime.now().microsecondsSinceEpoch}';
    final file = File(path);
    try {
      await file.safeWriteAsString(data);
      return await _interface.validateConfig(path);
    } finally {
      await file.safeDelete();
    }
  }

  Future<String> updateConfig(UpdateParams updateParams) async {
    return _interface.updateConfig(updateParams);
  }

  /// Establish TUN / startListener only after native setupConfig **confirmed** empty success.
  /// Transport unconfirmed is nonempty and must not preload.
  @visibleForTesting
  static bool shouldPreloadVpnAfterSetup(String message) => message.isEmpty;

  Future<String> setupConfig({
    required SetupParams params,
    required SetupState setupState,
    FutureOr<void> Function()? preloadInvoke,
  }) async {
    final message = await _interface.setupConfig(params);
    if (shouldPreloadVpnAfterSetup(message)) {
      await preloadInvoke?.call();
    }
    return message;
  }

  Future<List<Group>> getProxiesGroups({
    required ProxiesSortType sortType,
    required DelayMap delayMap,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
  }) async {
    final proxiesData = await _interface.getProxies();
    return toGroupsTask(
      ComputeGroupsState(
        proxiesData: proxiesData,
        sortType: sortType,
        delayMap: delayMap,
        selectedMap: selectedMap,
        defaultTestUrl: defaultTestUrl,
      ),
    );
  }

  Future<List<Group>> materializeProfileSnapshotGroups({
    required String profilePath,
    required Map<String, String> selectedMap,
    required ProxiesSortType sortType,
    required DelayMap delayMap,
    required String defaultTestUrl,
  }) async {
    final proxiesData = await _interface.materializeProfileSnapshot(
      profilePath: profilePath,
      selectedMap: selectedMap,
      defaultTestUrl: defaultTestUrl,
    );
    return toGroupsTask(
      ComputeGroupsState(
        proxiesData: proxiesData,
        sortType: sortType,
        delayMap: delayMap,
        selectedMap: selectedMap,
        defaultTestUrl: defaultTestUrl,
      ),
    );
  }

  Future<List<Map<String, dynamic>>> normalizeProviderContent(List<int> bytes) {
    return _interface.normalizeProviderContent(bytes);
  }

  Future<ProxiesData> getProxiesData() {
    return _interface.getProxies();
  }

  Future<List<Proxy>> getRuntimeLeafProxies() async {
    return getLeafProxiesFromProxiesData(await getProxiesData());
  }

  FutureOr<String> changeProxy(ChangeProxyParams changeProxyParams) async {
    return await _interface.changeProxy(changeProxyParams);
  }

  FutureOr<String> unfixProxy(UnfixProxyParams unfixProxyParams) async {
    return await _interface.unfixProxy(unfixProxyParams);
  }

  Map<String, dynamic>? _tryDecodeMap(String raw) {
    if (raw.isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  T _parseMapOr<T>(
    String raw,
    T fallback,
    T Function(Map<String, dynamic>) parse,
  ) {
    final map = _tryDecodeMap(raw);
    if (map == null) return fallback;
    try {
      return parse(map);
    } on TypeError {
      return fallback;
    }
  }

  Future<List<TrackerInfo>> getConnections() async {
    final map = _tryDecodeMap(await _interface.getConnections());
    final connectionsRaw = map?['connections'];
    if (connectionsRaw is! List) return [];
    final parsed = <TrackerInfo>[];
    for (final item in connectionsRaw) {
      if (item is! Map) continue;
      try {
        parsed.add(TrackerInfo.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return parsed;
  }

  Future<void> closeConnection(String id) async {
    await _interface.closeConnection(id);
  }

  Future<bool> closeConnections() async {
    return _interface.closeConnections();
  }

  Future<void> resetConnections() async {
    await _interface.resetConnections();
  }

  Future<List<ExternalProvider>> getExternalProviders({
    bool requireResponse = false,
  }) async {
    final externalProvidersRawString = await _interface.getExternalProviders();
    if (externalProvidersRawString.isEmpty) {
      if (requireResponse) throw StateError('Provider list unavailable');
      return [];
    }
    final externalProviders =
        (await externalProvidersRawString.commonToJSON<List<dynamic>>())
            .map((item) => ExternalProvider.fromJson(item))
            .toList();
    return externalProviders;
  }

  Future<ExternalProvider?> getExternalProvider(
    String externalProviderName,
  ) async {
    return _parseMapOr(
      await _interface.getExternalProvider(externalProviderName),
      null,
      ExternalProvider.fromJson,
    );
  }

  Future<String> updateGeoData(UpdateGeoDataParams params, {String? url}) {
    return url == null
        ? _interface.updateGeoData(params)
        : _interface.updateGeoData(params, url: url);
  }

  Future<String?> updateGeoDataIfCurrent(
    UpdateGeoDataParams params,
    bool Function() isCurrent, {
    String? url,
  }) {
    return url == null
        ? _interface.updateGeoDataIfCurrent(params, isCurrent)
        : _interface.updateGeoDataIfCurrent(params, isCurrent, url: url);
  }

  static const staleProviderMessage = CoreHandlerInterface.staleProviderMessage;

  Future<String> sideLoadExternalProvider({
    required ExternalProvider provider,
    required String data,
  }) {
    return _interface.sideLoadExternalProvider(
      provider: provider,
      data: data,
    );
  }

  Future<String> updateExternalProvider(ExternalProvider provider) {
    return _interface.updateExternalProvider(provider);
  }

  Future<bool> startListener() async {
    return _interface.startListener();
  }

  Future<bool> stopListener() async {
    return _interface.stopListener();
  }

  Future<bool> stopCoreListenerOnly() async {
    return _interface.stopCoreListenerOnly();
  }

  Future<Delay> getDelay(String url, String proxyName) async {
    return _parseMapOr(
      await _interface.asyncTestDelay(url, proxyName),
      Delay(name: proxyName, value: -1, url: url),
      Delay.fromJson,
    );
  }

  Future<String> mediaCheck(
    String proxyName, {
    int? profileId,
    bool healthOnly = false,
    String mode = 'full',
    String? batchOp,
    String? batchId,
    String? digest,
    bool Function()? isCurrent,
  }) async {
    final profilePath = profileId == null
        ? null
        : await appPath.getProfilePath(profileId.toString());
    // A background task may lose its runtime identity while awaiting the path.
    if (isCurrent != null && !isCurrent()) return '';
    return _interface.mediaCheck(
      proxyName,
      profilePath: profilePath,
      batchOp: batchOp,
      isCurrent: isCurrent,
      batchId: batchId,
      digest: digest,
      healthOnly: healthOnly,
      mode: mode,
    );
  }

  // Single canonicalization contract for the config APIs: RawConfig marshals
  // rules under the json tag "rule" and every entry point must produce the
  // same Dart map. An empty result means Core did not return a config at all
  // (e.g. the invoke timed out and was faked as success); treat that as a
  // failure so snapshot preservation falls back instead of overlaying.
  Map<String, dynamic> _normalizeConfigResult(dynamic data) {
    if (data is! Map || data.isEmpty) {
      throw StateError('Mihomo normalization returned no config');
    }
    final map = Map<String, dynamic>.from(data);
    map['rules'] = map['rule'];
    map.remove('rule');
    return map;
  }

  Future<Map<String, dynamic>> getConfig(int id) async {
    final profilePath = await appPath.getProfilePath(id.toString());
    return getConfigAtPath(profilePath);
  }

  /// Normalizes the config at [path]. Used by the single-snapshot path to
  /// hand Core the exact snapshot bytes via a short file path instead of
  /// sending the whole profile over the Android Binder.
  Future<Map<String, dynamic>> getConfigAtPath(String path) async {
    final res = await _interface.getConfig(path);
    if (res.isSuccess) {
      return _normalizeConfigResult(res.data);
    } else {
      throw res.message;
    }
  }

  Future<Map<String, dynamic>?> getEffectiveRuntime(String digest) =>
      _interface.getEffectiveRuntime(digest);

  Future<Traffic> getTraffic(bool onlyStatisticsProxy) async {
    return _parseMapOr(
      await _interface.getTraffic(onlyStatisticsProxy),
      const Traffic(),
      Traffic.fromJson,
    );
  }

  Future<IpInfo?> getCountryCode(String ip) async {
    final countryCode = await _interface.getCountryCode(ip);
    if (countryCode.isEmpty) {
      return null;
    }
    return IpInfo(ip: ip, countryCode: countryCode);
  }

  Future<Traffic> getTotalTraffic(bool onlyStatisticsProxy) async {
    return _parseMapOr(
      await _interface.getTotalTraffic(onlyStatisticsProxy),
      const Traffic(),
      Traffic.fromJson,
    );
  }

  Future<TrafficSnapshot> getTrafficSnapshot(bool onlyStatisticsProxy) async {
    return _parseMapOr(
      await _interface.getTrafficSnapshot(onlyStatisticsProxy),
      const TrafficSnapshot(),
      TrafficSnapshot.fromJson,
    );
  }

  /// A missing or incomplete dashboard sample must not replace the last
  /// confirmed totals with zeros, especially after a counter scope change.
  Future<TrafficSnapshot?> getDashboardTrafficSnapshot(bool onlyProxy) async {
    final raw = await _interface.getTrafficSnapshot(onlyProxy);
    if (raw.isEmpty) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return null;
      for (final key in const ['up', 'down', 'totalUp', 'totalDown']) {
        final value = data[key];
        if (value is! num || !value.isFinite || value < 0) return null;
      }
      return TrafficSnapshot.fromJson(data);
    } on FormatException {
      return null;
    }
  }

  Future<Object?> getDashboardInsights(String fields) =>
      _interface.getDashboardRuntime(fields);

  /// All active core connections and Go heap spans plus stacks, in bytes.
  Future<({int connections, int? memoryBytes})?> getDashboardRuntime() async {
    try {
      final reply = await _interface.getDashboardRuntime();
      if (reply case {'connections': final int count} when count >= 0) {
        final memory = reply['memoryBytes'];
        return (
          connections: count,
          memoryBytes: memory is int && memory > 0 ? memory : null,
        );
      }
    } on Exception {
      // A failed read must not look like a successful zero-connection sample.
      return null;
    }
    return null;
  }

  Future<int> getMemory() async {
    final value = await _interface.getMemory();
    if (value.isEmpty) {
      return 0;
    }
    return int.tryParse(value.trim()) ?? 0;
  }

  void resetTraffic() {
    _interface.resetTraffic();
  }

  void startLog() {
    _interface.startLog();
  }

  void stopLog() {
    _interface.stopLog();
  }

  Future<void> requestGc() async {
    await _interface.forceGc();
  }

  Future<void> destroy() async {
    await _interface.destroy();
  }

  Future<void> crash() async {
    await _interface.crash();
  }

  Future<String> deleteFile(String path) async {
    return _interface.deleteFile(path);
  }
}

final coreController = CoreController();
