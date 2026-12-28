import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/state.dart';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/interface.dart';

Future<bool> stopListenerAndNativeService({
  required Future<bool> Function() stopCoreListenerOnly,
  required Future<bool> Function() stopNativeService,
}) async {
  // Native lifecycle state is authoritative. Listener cleanup is best-effort
  // and must never prevent the physical service stop from being attempted.
  try {
    await stopCoreListenerOnly();
  } catch (_) {}
  return stopNativeService();
}

Future<String> runCorePreloadHandshake({
  required Future<String?> Function() initTransport,
  required Future<String?> Function() syncState,
  required void Function() markConnected,
  bool Function()? isCurrent,
}) async {
  final initResult = await initTransport();
  if (isCurrent != null && !isCurrent()) {
    commonPrint.log('core-preload: init superseded', logLevel: LogLevel.warning);
    return CoreCommandOutcome.unconfirmed;
  }
  if (initResult == null) {
    commonPrint.log('core-preload: init returned null', logLevel: LogLevel.warning);
    return CoreCommandOutcome.unconfirmed;
  }
  if (initResult.isNotEmpty) {
    commonPrint.log('core-preload: init error=$initResult', logLevel: LogLevel.warning);
    return initResult;
  }
  final syncResult = await syncState();
  if (isCurrent != null && !isCurrent()) {
    commonPrint.log('core-preload: syncState superseded', logLevel: LogLevel.warning);
    return CoreCommandOutcome.unconfirmed;
  }
  if (syncResult == null) {
    commonPrint.log('core-preload: syncState returned null', logLevel: LogLevel.warning);
    return CoreCommandOutcome.unconfirmed;
  }
  if (syncResult.isNotEmpty) {
    commonPrint.log('core-preload: syncState error=$syncResult', logLevel: LogLevel.warning);
    return syncResult;
  }
  markConnected();
  return '';
}

// A missing or explicitly unconfirmed reply says nothing about whether a
// mutation took effect. Never pass the request or its response to diagnostics.
DiagnosticEvent? coreReplyIncident(
  ActionResult? result, {
  bool malformed = false,
}) {
  if (malformed) return DiagnosticEvent.coreParseFailed;
  if (result == null) return DiagnosticEvent.coreTransportUnknown;
  if (result.code != ResultType.error) return null;
  final data = result.data;
  if (data is String &&
      (data == CoreCommandOutcome.unconfirmed ||
          data.startsWith('unconfirmed:'))) {
    return DiagnosticEvent.coreTransportUnknown;
  }
  return DiagnosticEvent.coreRejected;
}

DiagnosticEvent coreMissingCategory(ActionMethod method) => switch (method) {
  ActionMethod.getExternalProviders ||
  ActionMethod.getExternalProvider ||
  ActionMethod.updateExternalProvider ||
  ActionMethod.sideLoadExternalProvider => DiagnosticEvent.coreMissingProvider,
  ActionMethod.getTraffic ||
  ActionMethod.getTotalTraffic ||
  ActionMethod.getTrafficSnapshot ||
  ActionMethod.getDashboardRuntime ||
  ActionMethod.getMemory => DiagnosticEvent.coreMissingStats,
  _ => DiagnosticEvent.coreMissingOther,
};

class CoreLib extends CoreHandlerInterface {
  static CoreLib? _instance;

  Completer<bool> _connectedCompleter = Completer();
  int _preloadEpoch = 0;
  int _inFlightPreloads = 0;

  CoreLib._internal();

  @override
  Future<String> preload() async {
    if (_connectedCompleter.isCompleted) {
      return '';
    }
    final epoch = _preloadEpoch;
    final completer = _connectedCompleter;
    _inFlightPreloads++;
    try {
      return await runCorePreloadHandshake(
        initTransport: () async => service?.init().withTimeout(
          timeout: const Duration(seconds: 8),
          tag: 'service init',
          onTimeout: () => 'service init timeout',
        ),
        syncState: () async => service
            ?.syncState(globalState.container.read(sharedStateProvider))
            .withTimeout(
              timeout: const Duration(seconds: 8),
              tag: 'service syncState',
              onTimeout: () => 'service syncState timeout',
            ),
        isCurrent: () =>
            epoch == _preloadEpoch && identical(completer, _connectedCompleter),
        markConnected: () => completer.safeCompleter(true),
      );
    } finally {
      if (_inFlightPreloads > 0) _inFlightPreloads--;
    }
  }

  factory CoreLib() {
    _instance ??= CoreLib._internal();
    return _instance!;
  }

  @override
  FutureOr<bool> destroy() async {
    return true;
  }

  @override
  Future<bool> shutdown(_) async {
    final wasConnected = _connectedCompleter.isCompleted;
    final wasPreloading = _inFlightPreloads > 0;
    _preloadEpoch++;
    _connectedCompleter = Completer();
    if (!wasConnected && !wasPreloading) {
      return false;
    }
    final svc = service;
    if (svc == null) {
      return false;
    }
    return svc.shutdown();
  }

  @override
  Future<bool> startListener() async {
    return await service?.start() ?? false;
  }

  @override
  Future<bool> stopListener() async {
    return await service?.stop() ?? false;
  }

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    final id = '${method.name}#${utils.id}';
    return CoreIpcTrace.run<T>(
      id: id,
      method: method.name,
      body: () async {
        final diagnostics = BetaDiagnostics.scope();
        final ActionResult? result;
        // Only the observed terminal result emits an incident. A late reply
        // after the deadline can still set this flag but cannot emit again.
        var malformed = false;
        try {
          result = await service?.invokeAction(
            Action(id: id, method: method, data: data),
            timeout: timeout,
            onMalformedReply: () => malformed = true,
          );
        } catch (_) {
          diagnostics.recordIncident(
            DiagnosticEvent.coreTransportUnknown,
            detail: coreMissingCategory(method),
          );
          rethrow;
        }
        final incident = coreReplyIncident(result, malformed: malformed);
        if (incident != null) {
          diagnostics.recordIncident(
            incident,
            detail: incident == DiagnosticEvent.coreTransportUnknown
                ? coreMissingCategory(method)
                : null,
          );
        }
        if (result == null) {
          CoreIpcTrace.classify(id, 'transport_null_or_timeout');
          return null;
        }
        if (result.code == ResultType.error) {
          CoreIpcTrace.classify(id, 'core_error');
        } else {
          CoreIpcTrace.classify(id, 'success');
        }
        try {
          return await parasResult<T>(result);
        } catch (_) {
          if (incident == null) {
            diagnostics.recordIncident(DiagnosticEvent.coreParseFailed);
          }
          CoreIpcTrace.classify(id, 'parse_error');
          rethrow;
        }
      },
    );
  }

  @override
  Completer get completer => _connectedCompleter;
}

CoreLib? get coreLib => system.isAndroid ? CoreLib() : null;
