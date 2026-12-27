import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:collection/collection.dart';
import 'package:fl_clash/services/settings/vpn_receipt.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class SettingsFence {
  const SettingsFence({
    required this.sessionId,
    required this.state,
    required this.epoch,
    required this.configRevision,
    this.listenerFailureRevision,
    this.vpn,
  });

  final int sessionId;
  final String state;
  final String epoch;
  final String configRevision;
  // Advisory detail on a fresh read. Native checks the full fence again.
  final String? listenerFailureRevision;
  final Map<String, dynamic>? vpn;

  // Write authorization remains tied to the native fence alone. Reads
  // additionally require stable listener and physical interface evidence.
  bool sameReadback(SettingsFence? other) =>
      other != null &&
      this == other &&
      listenerFailureRevision == other.listenerFailureRevision &&
      const DeepCollectionEquality().equals(vpn, other.vpn);

  static SettingsFence? _decode(
    dynamic raw, {
    String? listenerFailureRevision,
    Object? vpn,
    bool permissionMissing = false,
  }) {
    if (raw case {
      'sessionId': final int id,
      'state': final String state,
      'epoch': final String epoch,
      'configRevision': final String revision,
    }) {
      if (state.isEmpty || epoch.isEmpty || revision.isEmpty) return null;
      return SettingsFence(
        sessionId: id,
        state: state,
        epoch: epoch,
        configRevision: revision,
        listenerFailureRevision: listenerFailureRevision,
        vpn: decodeVpnReadback(
          vpn,
          sessionId: id,
          state: state,
          permissionMissing: permissionMissing,
        ),
      );
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'sessionId': sessionId,
    'state': state,
    'epoch': epoch,
    'configRevision': configRevision,
  };

  @override
  bool operator ==(Object other) =>
      other is SettingsFence &&
      sessionId == other.sessionId &&
      state == other.state &&
      epoch == other.epoch &&
      configRevision == other.configRevision;

  @override
  int get hashCode => Object.hash(sessionId, state, epoch, configRevision);
}

class SettingsWriteResult {
  const SettingsWriteResult({
    required this.message,
    this.fence,
    this.stage,
    this.rollback,
    this.degraded = false,
    this.sequenceFloor,
    this.operationId,
    this.selection,
  });
  final bool degraded;
  final int? sequenceFloor;
  final String? operationId;
  final String? selection;
  final String? stage;
  final String? rollback;
  final SettingsFence? fence;
  final String message;
}

abstract mixin class ServiceListener {
  void onServiceEvent(CoreEvent event) {}

  void onServiceCrash(String message) {}
}

class Service {
  static Service? _instance;
  late MethodChannel methodChannel;
  ReceivePort? receiver;

  final ObserverList<ServiceListener> _listeners =
      ObserverList<ServiceListener>();

  factory Service() {
    _instance ??= Service._internal();
    return _instance!;
  }

  Service._internal() {
    methodChannel = const MethodChannel('$methodChannelPrefix/service');
    methodChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'event':
          final data = call.arguments as String? ?? '';
          if (data.isEmpty) return;
          try {
            final decoded = json.decode(data);
            if (decoded is! Map) return;
            final result = ActionResult.fromJson(
              Map<String, Object?>.from(decoded),
            );
            final eventData = result.data;
            if (eventData is! Map) return;
            final event = CoreEvent.fromJson(
              Map<String, Object?>.from(eventData),
            );
            for (final listener in _listeners.toList()) {
              try {
                listener.onServiceEvent(event);
              } catch (e) {
                commonPrint.log(
                  'Service event listener error: $e',
                  logLevel: LogLevel.warning,
                );
              }
            }
          } catch (e) {
            commonPrint.log(
              'Service event decode error: $e',
              logLevel: LogLevel.warning,
            );
          }
          break;
        case 'crash':
          final message = call.arguments as String? ?? '';
          for (final listener in _listeners.toList()) {
            try {
              listener.onServiceCrash(message);
            } catch (e) {
              commonPrint.log(
                'Service crash listener error: $e',
                logLevel: LogLevel.warning,
              );
            }
          }
          break;
        default:
          throw MissingPluginException();
      }
    });
  }

  Future<ActionResult?> invokeAction(
    Action action, {
    Duration? timeout,
    VoidCallback? onMalformedReply,
  }) {
    final budget =
        timeout ??
        switch (action.method) {
          ActionMethod.getTraffic ||
          ActionMethod.getTotalTraffic ||
          ActionMethod.getTrafficSnapshot ||
          ActionMethod.getEffectiveRuntime ||
          ActionMethod.getDashboardRuntime ||
          ActionMethod.getMemory ||
          ActionMethod.asyncTestDelay => const Duration(seconds: 6),
          ActionMethod.mediaCheck => const Duration(seconds: 15),
          ActionMethod.materializeProfileSnapshot => const Duration(
            seconds: 30,
          ),
          _ => const Duration(minutes: 3),
        };
    if (budget <= Duration.zero) return Future.value();
    final ms = budget.inMilliseconds.clamp(1, 180000).toInt();
    return _dispatchAction(
      action,
      ms,
      onMalformedReply,
    ).timeout(Duration(milliseconds: ms), onTimeout: () => null);
  }

  Future<ActionResult?> _dispatchAction(
    Action action,
    int ms,
    VoidCallback? onMalformedReply,
  ) async {
    // Keep a single JSON string for older plugins and the core. Android reads
    // only this prefix, without parsing a potentially large nested request.
    final request = json.encode({'timeout-ms': ms, ...action.toJson()});
    try {
      final data = await methodChannel.invokeMethod<String>(
        'invokeAction',
        request,
      );
      if (data == null || data.isEmpty) return null;
      final raw = await data.commonToJSON<Map<String, dynamic>>();
      if (raw['id'] != action.id ||
          raw['method'] != action.method.name) {
        // Well-formed but unrelated replies do not confirm this command.
        return null;
      }
      if ((raw['code'] != 0 && raw['code'] != -1) ||
          (raw['code'] == -1 && raw['data'] == null)) {
        onMalformedReply?.call();
        return null;
      }
      return ActionResult.fromJson(raw);
    } on FormatException {
      onMalformedReply?.call();
      return null;
    } on TypeError {
      onMalformedReply?.call();
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<int?> stopEpoch() => methodChannel.invokeMethod<int>('stopEpoch');

  Future<bool> start({int? expectedStopEpoch}) async {
    return await methodChannel.invokeMethod<bool>('start', expectedStopEpoch) ??
        false;
  }

  Future<bool> clearTaskRemovalStop() async {
    return await methodChannel.invokeMethod<bool>('clearTaskRemovalStop') ??
        false;
  }

  Future<bool> stop() async {
    return await methodChannel.invokeMethod<bool>('stop') ?? false;
  }

  /// Bypass the launch-time snapshot cache. An absent remote is unknown.
  Future<SettingsFence?> freshSettingsFence() async {
    try {
      final payload = await methodChannel
          .invokeMethod<String>('freshSettingsFence')
          .timeout(const Duration(seconds: 4));
      if (payload == null) return null;
      final reply = jsonDecode(payload);
      return SettingsFence._decode(
        reply['fence'],
        listenerFailureRevision: reply['listenerFailureRevision'] as String?,
        vpn: reply['vpn'],
        permissionMissing: reply['vpnPermissionMissing'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  /// The journal already exists. Native serializes this handoff with startup
  /// and returns a fresh revision, invalidating all earlier configuration work.
  Future<void> prepareRestore() async {
    const failure = 'Backup restore could not acquire the native session';
    final before = await freshSettingsFence();
    if (before == null) throw StateError(failure);
    final receipt = await conditionalSettingsWrite(
      before,
      'prepareRestore',
      before.configRevision,
    ).timeout(const Duration(seconds: 8));
    final after = receipt.fence;
    if (receipt.stage != 'restorePrepared' ||
        receipt.operationId != before.configRevision ||
        receipt.message.isNotEmpty ||
        after == null ||
        after.sessionId != before.sessionId ||
        after.state != before.state ||
        after.configRevision == before.configRevision ||
        after != await freshSettingsFence()) {
      throw StateError(failure);
    }
  }

  Future<SettingsWriteResult> conditionalSettingsWrite(
    SettingsFence expected,
    String operation,
    String data, {
    String? stagedName,
    String? expectedSha256,
    String? currentSha256,
    int? profileId,
    String? profileOwner,
    String? setupData,
  }) async {
    const unknown = SettingsWriteResult(
      message: 'Settings change was not confirmed',
    );
    try {
      final payload = await methodChannel
          .invokeMethod<String>(
            'conditionalSettingsWrite',
            jsonEncode({
              'expected': expected,
              'operation': operation,
              'data': data,
              'stagedName': ?stagedName,
              'expectedSha256': ?expectedSha256,
              'currentSha256': ?currentSha256,
              'profileId': ?profileId,
              'profileOwner': ?profileOwner,
              'setupData': ?setupData,
            }),
          )
          .timeout(const Duration(seconds: 185));
      if (payload == null) return unknown;
      final reply = jsonDecode(payload);
      final fence = SettingsFence._decode(reply['fence']);
      final message = reply['message'];
      if (fence == null || message is! String) return unknown;
      return SettingsWriteResult(
        message: message,
        fence: fence,
        stage: reply['stage'] as String?,
        rollback: reply['rollback'] as String?,
        degraded: reply['degraded'] as bool? ?? false,
        sequenceFloor: reply['sequenceFloor'] as int?,
        operationId: reply['operationId'] as String?,
        selection: reply['selection'] as String?,
      );
    } catch (_) {
      return unknown;
    }
  }

  Future<String?> init() async {
    return methodChannel.invokeMethod<String>('init');
  }

  Future<String?> syncState(SharedState state) async {
    return methodChannel.invokeMethod<String>('syncState', json.encode(state));
  }

  Future<bool> shutdown() async {
    return await methodChannel.invokeMethod<bool>('shutdown') ?? false;
  }

  Future<DateTime?> getRunTime() async {
    final ms = await methodChannel.invokeMethod<int>('getRunTime') ?? 0;
    if (ms == 0) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<Map<String, dynamic>?> getSmartPauseDiagnostics() async {
    try {
      final raw = await methodChannel
          .invokeMethod<String>('getSmartPauseDiagnostics')
          .timeout(const Duration(seconds: 3));
      return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> getSessionSnapshot() async {
    final raw = await methodChannel.invokeMethod<dynamic>('getSessionSnapshot');
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return const {};
  }

  Future<List<String>> getLocalIpAddresses() async {
    final result = await methodChannel.invokeMethod<List>(
      'getLocalIpAddresses',
    );
    return result?.cast<String>() ?? [];
  }

  Future<bool> smartStop() async {
    return await methodChannel.invokeMethod<bool>('smartStop') ?? false;
  }

  Future<bool> smartResume({bool manual = false}) async {
    return await methodChannel.invokeMethod<bool>('smartResume', manual) ??
        false;
  }

  Future<void> setSmartStopped(bool value) async {
    await methodChannel.invokeMethod<bool>('setSmartStopped', value);
  }

  Future<bool> isSmartStopped() async {
    return await methodChannel.invokeMethod<bool>('isSmartStopped') ?? false;
  }

  Future<bool> updateSmartPauseConfig({
    required bool enabled,
    required List<String> trustedNetworks,
    List<String> triggerApplications = const [],
    required bool closeConnections,
  }) async {
    return await methodChannel.invokeMethod<bool>('updateSmartPauseConfig', {
          'enabled': enabled,
          'trustedNetworks': trustedNetworks,
          'triggerApplications': triggerApplications,
          'closeConnections': closeConnections,
        }) ??
        false;
  }

  Future<bool> reevaluateSmartPause() async {
    return await methodChannel.invokeMethod<bool>('reevaluateSmartPause') ??
        false;
  }

  Future<bool> hasUsageAccess() async =>
      await methodChannel.invokeMethod<bool>('hasUsageAccess') ?? false;

  Future<bool> openUsageAccessSettings() async =>
      await methodChannel.invokeMethod<bool>('openUsageAccessSettings') ??
      false;

  bool get hasListeners {
    return _listeners.isNotEmpty;
  }

  void addListener(ServiceListener listener) {
    _listeners.add(listener);
  }

  void removeListener(ServiceListener listener) {
    _listeners.remove(listener);
  }
}

Service? get service => system.isAndroid ? Service() : null;
