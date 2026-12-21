import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/provider_payload.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:flutter/foundation.dart' show kDebugMode, protected;

// Only coarse wait context crosses into diagnostics. Never log payloads,
// profile identifiers, query strings or individual network addresses.
class CoreWaitContext {
  static int _backgrounds = 0;
  static bool _foreground = true;

  static void foreground(bool active) {
    if (_foreground && !active) _backgrounds++;
    _foreground = active;
  }

  final int _atStart = _backgrounds;
  final bool _startedInBackground = !_foreground;

  Iterable<DiagnosticEvent> classify(ActionMethod method, int elapsedMs) sync* {
    yield method.name.startsWith('get') || method == ActionMethod.validateConfig
        ? DiagnosticEvent.coreWaitRead
        : DiagnosticEvent.coreWaitChange;
    if (_startedInBackground || _backgrounds != _atStart) {
      yield DiagnosticEvent.coreWaitBackground;
    }
    if (elapsedMs > 12000) yield DiagnosticEvent.coreWaitDelayed;
  }
}

mixin CoreInterface {
  Future<bool> init(InitParams params);

  Future<String> preload();

  Future<bool> shutdown(bool isUser);

  Future<bool> get isInit;

  Future<bool> forceGc();

  Future<String> validateConfig(String path);

  Future<Result> getConfig(String path);

  Future<String> asyncTestDelay(String url, String proxyName);

  Future<String> mediaCheck(
    String proxyName, {
    String? profilePath,
    Duration? timeout,
    bool healthOnly = false,
    String mode = 'full',
    String? batchOp,
    String? batchId,
    String? digest,
    bool Function()? isCurrent,
  });

  Future<String> updateConfig(UpdateParams updateParams);

  Future<String> setupConfig(SetupParams setupParams);

  Future<ProxiesData> getProxies();

  Future<ProxiesData> materializeProfileSnapshot({
    required String profilePath,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
  });

  Future<List<Map<String, dynamic>>> normalizeProviderContent(
    List<int> bytes,
  );

  Future<String> changeProxy(ChangeProxyParams changeProxyParams);

  Future<String> unfixProxy(UnfixProxyParams unfixProxyParams);

  Future<bool> startListener();

  Future<bool> stopListener();

  /// Stops only the Core event listener without changing the native VPN
  /// service/session lifecycle.
  Future<bool> stopCoreListenerOnly();

  Future<String> getExternalProviders();

  Future<String>? getExternalProvider(String externalProviderName);

  Future<String> updateGeoData(UpdateGeoDataParams params);

  Future<String?> updateGeoDataIfCurrent(
    UpdateGeoDataParams params,
    bool Function() isCurrent,
  );

  Future<String> sideLoadExternalProvider({
    required ExternalProvider provider,
    required String data,
  });

  Future<String> updateExternalProvider(ExternalProvider provider);

  FutureOr<String> getTraffic(bool onlyStatisticsProxy);

  FutureOr<String> getTotalTraffic(bool onlyStatisticsProxy);

  FutureOr<String> getTrafficSnapshot(bool onlyStatisticsProxy);

  Future<Object?> getDashboardRuntime([String? fields]);

  FutureOr<String> getCountryCode(String ip);

  FutureOr<String> getMemory();

  FutureOr<void> resetTraffic();

  FutureOr<void> startLog();

  FutureOr<void> stopLog();

  Future<bool> crash();

  FutureOr<String> getConnections();

  FutureOr<bool> closeConnection(String id);

  FutureOr<String> deleteFile(String path);

  FutureOr<bool> closeConnections();

  FutureOr<bool> resetConnections();
}

abstract class CoreHandlerInterface with CoreInterface {
  Completer get completer;

  FutureOr<bool> destroy();

  @protected
  bool get watchCoreInvocations => watchExecution;

  bool _shouldLogInvoke(ActionMethod method) {
    return switch (method) {
      ActionMethod.sideLoadExternalProvider ||
      ActionMethod.normalizeProviderContent ||
      ActionMethod.mediaCheck ||
      ActionMethod.getTraffic ||
      ActionMethod.getTotalTraffic ||
      ActionMethod.getTrafficSnapshot ||
      ActionMethod.getEffectiveRuntime ||
      ActionMethod.getDashboardRuntime ||
      ActionMethod.getMemory ||
      ActionMethod.getConnections => false,
      _ => true,
    };
  }

  Future<T?> _invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
    bool Function()? isCurrent,
  }) async {
    final preWait = Stopwatch()..start();
    final connection = completer;
    // Periodic reads have another sample scheduled. Never queue a stale
    // sample behind initialization or a reconnect.
    if (!connection.isCompleted && const {
      ActionMethod.getDashboardRuntime,
      ActionMethod.getTrafficSnapshot,
      ActionMethod.getEffectiveRuntime,
    }.contains(method)) {
      return null;
    }
    final wait = connection.isCompleted ? null : CoreWaitContext();
    // Already-ready traffic and memory reads take no diagnostic slot.
    final operation = connection.isCompleted
        ? null
        : BetaDiagnostics.begin(DiagnosticOperation.core);
    try {
      await connection.future.timeout(const Duration(seconds: 10));
    } catch (_) {
      preWait.stop();
      if (wait != null) {
        for (final event in wait.classify(method, preWait.elapsedMilliseconds)) {
          operation?.record(event);
        }
      }
      operation?.finish(
        DiagnosticEvent.coreNotReady,
        durationMs: preWait.elapsedMilliseconds,
      );
      commonPrint.log(
        'Invoke ${method.name} result=not_ready ms=${preWait.elapsedMilliseconds}',
        logLevel: LogLevel.error,
      );
      CoreIpcTrace.noteNotReady(
        method.name,
        preinvokeWaitMs: preWait.elapsedMilliseconds,
      );
      return null;
    }
    operation?.cancel();
    if (!identical(completer, connection)) return null;
    if (isCurrent != null && !isCurrent()) return null;
    if (!kDebugMode || !watchCoreInvocations || !_shouldLogInvoke(method)) {
      return invoke<T>(method: method, data: data, timeout: timeout);
    }
    // Only inspect the size of already encoded text. Never stringify arbitrary
    // payloads, return values or exceptions, even in a debug build.
    final units = data is String ? data.length : null;
    final watch = Stopwatch()..start();
    var outcome = 'exception';
    try {
      final value = await invoke<T>(
        method: method,
        data: data,
        timeout: timeout,
      );
      outcome = value == null ? 'no_reply' : 'returned';
      return value;
    } finally {
      watch.stop();
      commonPrint.log(
        'Invoke ${method.name} result=$outcome ms=${watch.elapsedMilliseconds}'
        '${units == null ? '' : ' utf16=$units'}',
      );
    }
  }

  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  });

  /// Command-style Core String APIs. Null transport is unconfirmed, not `""`.
  Future<String> _invokeCommandString({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    final raw = await _invoke<String>(
      method: method,
      data: data,
      timeout: timeout,
    );
    return CoreCommandOutcome.fromInvoke(raw);
  }

  Future<T> parasResult<T>(ActionResult result) async {
    return switch (result.method) {
      ActionMethod.getConfig => result.toResult as T,
      _ => result.data as T,
    };
  }

  @override
  Future<bool> init(InitParams params) async {
    final diagnostics = BetaDiagnostics.scope();
    var initialized = false;
    try {
      initialized = await _invoke<bool>(
            method: ActionMethod.initClash,
            data: json.encode(params),
          ) ??
          false;
      return initialized;
    } finally {
      if (!initialized) diagnostics.record(DiagnosticEvent.coreInitFailed);
    }
  }

  @override
  Future<bool> shutdown(bool isUser);

  @override
  Future<bool> get isInit async {
    return await _invoke<bool>(method: ActionMethod.getIsInit) ?? false;
  }

  @override
  Future<bool> forceGc() async {
    return await _invoke<bool>(method: ActionMethod.forceGc) ?? false;
  }

  @override
  Future<String> validateConfig(String path) async {
    return _invokeCommandString(
      method: ActionMethod.validateConfig,
      data: path,
    );
  }

  @override
  Future<String> updateConfig(UpdateParams updateParams) async {
    return _invokeCommandString(
      method: ActionMethod.updateConfig,
      data: json.encode(updateParams),
    );
  }

  @override
  Future<Result> getConfig(String path) async {
    final res = await _invoke(method: ActionMethod.getConfig, data: path);
    return res ?? Result.success({});
  }

  @override
  Future<String> setupConfig(SetupParams setupParams) async {
    return _invokeCommandString(
      method: ActionMethod.setupConfig,
      data: json.encode(setupParams),
    );
  }

  @override
  Future<bool> crash() async {
    return await _invoke<bool>(method: ActionMethod.crash) ?? false;
  }

  @override
  Future<ProxiesData> getProxies() async {
    final data = await _invoke<Map<String, dynamic>>(
      method: ActionMethod.getProxies,
    );
    return data != null
        ? ProxiesData.fromJson(data)
        : const ProxiesData(proxies: {}, all: []);
  }

  @override
  Future<ProxiesData> materializeProfileSnapshot({
    required String profilePath,
    required Map<String, String> selectedMap,
    required String defaultTestUrl,
  }) async {
    final params = json.encode({
      'profilePath': profilePath,
      'selectedMap': selectedMap,
      'defaultTestUrl': defaultTestUrl,
    });
    final data = await _invoke<Map<String, dynamic>>(
      method: ActionMethod.materializeProfileSnapshot,
      data: params,
      timeout: const Duration(seconds: 30),
    );
    return data != null
        ? ProxiesData.fromJson(data)
        : const ProxiesData(proxies: {}, all: []);
  }

  @override
  Future<List<Map<String, dynamic>>> normalizeProviderContent(
    List<int> bytes,
  ) async {
    if (bytes.length > providerPayloadLimit) {
      throw const FormatException('Provider exceeds the 20 MiB limit');
    }
    const method = ActionMethod.normalizeProviderContent;
    Future<List<dynamic>?> send(String wire) =>
        _invoke<List<dynamic>>(method: method, data: wire);
    final data = bytes.length <= (providerInlineUnits - 2) ~/ 4 * 3
        ? await send(base64Encode(bytes))
        : await withProviderFile(
            header: {'method': method.name},
            content: bytes,
            invoke: send,
          );
    return data
            ?.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false) ??
        const [];
  }

  @override
  Future<String> changeProxy(ChangeProxyParams changeProxyParams) async {
    return _invokeCommandString(
      method: ActionMethod.changeProxy,
      data: json.encode(changeProxyParams),
    );
  }

  @override
  Future<String> unfixProxy(UnfixProxyParams unfixProxyParams) async {
    return _invokeCommandString(
      method: ActionMethod.unfixProxy,
      data: json.encode(unfixProxyParams),
    );
  }

  @override
  Future<String> getExternalProviders() async {
    return await _invoke<String>(method: ActionMethod.getExternalProviders) ??
        '';
  }

  @override
  Future<String> getExternalProvider(String externalProviderName) async {
    return await _invoke<String>(
          method: ActionMethod.getExternalProvider,
          data: externalProviderName,
        ) ??
        '';
  }

  @override
  Future<String> updateGeoData(UpdateGeoDataParams params) async {
    return _invokeCommandString(
      method: ActionMethod.updateGeoData,
      data: json.encode(params),
    );
  }

  /// Null means cancelled before dispatch. Once admitted, even a lost reply
  /// is a real attempt. Do not discard the outcome if the page later closes.
  @override
  Future<String?> updateGeoDataIfCurrent(
    UpdateGeoDataParams params,
    bool Function() isCurrent,
  ) async {
    bool? admitted;
    final raw = await _invoke<String>(
      method: ActionMethod.updateGeoData,
      data: json.encode(params),
      isCurrent: () => admitted = isCurrent(),
    );
    // If readiness itself timed out, the admission guard did not run.
    if (!(admitted ?? isCurrent())) return null;
    return CoreCommandOutcome.fromInvoke(raw);
  }

  static const staleProviderMessage = 'external provider changed during update';

  Future<String> _writeProvider(
    ActionMethod method,
    ExternalProvider provider, {
    String? data,
  }) async {
    if (provider.generation?.isNotEmpty != true) return staleProviderMessage;
    final target = {
      'providerName': provider.name,
      'type': provider.type,
      'generation': provider.generation!,
    };
    Future<String> send(String wire) =>
        _invokeCommandString(method: method, data: wire);
    if (data == null) return send(jsonEncode(target));
    if (data.length > providerPayloadLimit) {
      return 'Provider exceeds the 20 MiB limit';
    }
    if (data.length <= providerInlineUnits) {
      final wire = jsonEncode({...target, 'data': data});
      if (canInlineProvider(wire)) return send(wire);
    }
    try {
      return await withProviderFile(
        header: {'method': method.name, ...target},
        content: data,
        invoke: send,
      );
    } on FormatException {
      return 'Invalid provider payload or size (20 MiB limit)';
    } catch (_) {
      return CoreCommandOutcome.unconfirmed;
    }
  }

  @override
  Future<String> sideLoadExternalProvider({
    required ExternalProvider provider,
    required String data,
  }) => _writeProvider(ActionMethod.sideLoadExternalProvider, provider, data: data);

  @override
  Future<String> updateExternalProvider(ExternalProvider provider) =>
      _writeProvider(ActionMethod.updateExternalProvider, provider);

  @override
  Future<String> getConnections() async {
    return await _invoke<String>(method: ActionMethod.getConnections) ?? '';
  }

  @override
  Future<bool> closeConnections() async {
    return await _invoke<bool>(method: ActionMethod.closeConnections) ?? false;
  }

  @override
  Future<bool> resetConnections() async {
    return await _invoke<bool>(method: ActionMethod.resetConnections) ?? false;
  }

  @override
  Future<bool> closeConnection(String id) async {
    return await _invoke<bool>(
          method: ActionMethod.closeConnection,
          data: id,
        ) ??
        false;
  }

  @override
  Future<String> getTotalTraffic(bool onlyStatisticsProxy) async {
    return await _invoke<String>(
          method: ActionMethod.getTotalTraffic,
          data: onlyStatisticsProxy,
        ) ??
        '';
  }

  @override
  Future<String> getTraffic(bool onlyStatisticsProxy) async {
    return await _invoke<String>(
          method: ActionMethod.getTraffic,
          data: onlyStatisticsProxy,
        ) ??
        '';
  }

  @override
  Future<String> getTrafficSnapshot(bool onlyStatisticsProxy) async {
    return await _invoke<String>(
          method: ActionMethod.getTrafficSnapshot,
          data: onlyStatisticsProxy,
        ) ??
        '';
  }

  Future<String> preflightRuntime(String path) =>
      _invokeCommandString(method: ActionMethod.preflightRuntime, data: path);

  Future<Object?> readEffectiveRuntime(String digest) =>
      _invoke<Object>(method: ActionMethod.getEffectiveRuntime, data: digest);

  @override
  Future<Object?> getDashboardRuntime([String? fields]) =>
      _invoke<Object>(method: ActionMethod.getDashboardRuntime, data: fields);

  @override
  Future<String> deleteFile(String path) async {
    return _invokeCommandString(
      method: ActionMethod.deleteFile,
      data: path,
    );
  }

  @override
  FutureOr<void> resetTraffic() {
    _invoke(method: ActionMethod.resetTraffic);
  }

  @override
  FutureOr<void> startLog() {
    _invoke(method: ActionMethod.startLog);
  }

  @override
  FutureOr<void> stopLog() {
    _invoke<bool>(method: ActionMethod.stopLog);
  }

  @override
  Future<bool> startListener() async {
    return await _invoke<bool>(method: ActionMethod.startListener) ?? false;
  }

  @override
  Future<bool> stopListener() async {
    return stopCoreListenerOnly();
  }

  @override
  Future<bool> stopCoreListenerOnly() async {
    return await _invoke<bool>(method: ActionMethod.stopListener) ?? false;
  }

  @override
  Future<String> asyncTestDelay(String url, String proxyName) async {
    final delayParams = {
      'proxy-name': proxyName,
      'timeout': httpTimeoutDuration.inMilliseconds,
      'test-url': url,
    };
    return await _invoke<String>(
          method: ActionMethod.asyncTestDelay,
          data: json.encode(delayParams),
          timeout: const Duration(seconds: 6),
        ) ??
        json.encode(Delay(name: proxyName, value: -1, url: url));
  }

  @override
  Future<String> mediaCheck(
    String proxyName, {
    String? profilePath,
    Duration? timeout,
    bool healthOnly = false,
    String mode = 'full',
    String? batchOp,
    String? batchId,
    String? digest,
    bool Function()? isCurrent,
  }) async {
    final requestTimeout = timeout ?? Duration(seconds: healthOnly ? 12 : 15);
    final mediaCheckParams = {
      'proxy-name': proxyName,
      'profile-path': ?profilePath,
      'batchOp': ?batchOp,
      'batchId': ?batchId,
      'digest': ?digest,
      'timeout': requestTimeout.inMilliseconds,
      'health-only': healthOnly,
      'mode': mode,
    };
    return await _invoke<String>(
          method: ActionMethod.mediaCheck,
          data: json.encode(mediaCheckParams),
          isCurrent: isCurrent,
          timeout: requestTimeout,
        ) ??
        '';
  }

  @override
  Future<String> getCountryCode(String ip) async {
    return await _invoke<String>(
          method: ActionMethod.getCountryCode,
          data: ip,
        ) ??
        '';
  }

  @override
  Future<String> getMemory() async {
    return await _invoke<String>(method: ActionMethod.getMemory) ?? '';
  }
}
