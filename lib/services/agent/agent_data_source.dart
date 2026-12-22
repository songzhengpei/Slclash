import 'package:fl_clash/common/network_diagnostics_session.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/mihomo_config/effective_config.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'agent_runtime_source.dart';
import 'agent_trace_probe.dart';
import 'mcp_protocol.dart';

abstract interface class AgentDataSource implements AgentRuntimeSource {
  Future<JsonMap> traceProbe(Uri uri);
  Future<JsonMap> session();
  Future<EffectiveConfig?> effectiveConfig();
  ({int id, String name, String type})? get profile;
  bool get diagnosticsAvailable;
  Future<DiagnosticSnapshot> readDiagnostics();
  Future<JsonMap?> smartPause();
  Future<JsonMap> runtime();
  Future<JsonMap> probeNetwork();
  Future<List<TrackerInfo>> connections();
  Future<List<ExternalProvider>> providers();
  Future<JsonMap> resources();
}

class SlClashAgentDataSource
    with SlClashRuntimeSource
    implements AgentDataSource {
  const SlClashAgentDataSource();

  @override
  Future<JsonMap> traceProbe(Uri uri) => probeTraceTarget(uri);

  bool get _script =>
      globalState.container.read(currentProfileProvider)?.overwriteType ==
      OverwriteType.script;

  @override
  ({int id, String name, String type})? get profile {
    final p = globalState.container.read(currentProfileProvider);
    if (p == null) return null;
    // Imported profiles sometimes use their URL as the label.
    final name = p.realLabel.contains('://') ? p.id.toString() : p.realLabel;
    return (id: p.id, name: name, type: p.type.name);
  }

  @override
  Future<EffectiveConfig?> effectiveConfig() async {
    final container = globalState.container;
    // A fresh script evaluation could issue arbitrary XHR requests. Only
    // consume an existing preview for those profiles.
    if (_script) {
      return container.exists(effectiveConfigProvider)
          ? container.read(effectiveConfigProvider).asData?.value
          : null;
    }
    final subscription = container.listen(effectiveConfigProvider, (_, _) {});
    try {
      return await container.read(effectiveConfigProvider.future);
    } finally {
      subscription.close();
    }
  }

  @override
  Future<JsonMap> session() async {
    if (service == null) {
      return {'available': false, 'reason': 'service_unavailable'};
    }
    final container = globalState.container;
    final (snapshot, fence) = await (
      service!.getSessionSnapshot(),
      service!.freshSettingsFence(),
    ).wait;
    final queue = container.read(settingsApplyProvider);
    return {
      'vpnState': fence?.state ?? snapshot['state'],
      'sessionSnapshot': snapshot,
      'settingsFence': fence == null
          ? null
          : {
              ...fence.toJson(),
              'listenerFailureRevision': fence.listenerFailureRevision,
              'vpn': fence.vpn,
            },
      'settingsApplyQueue': {
        'phase': queue.phase.name,
        'lastError': queue.error,
        'reconnect': queue.reconnect,
        'revision': queue.revision,
      },
      'effectiveMode': _script
          ? (await effectiveConfig())?.resolved['mode']
          : container.read(effectiveModeProvider).name,
    };
  }

  @override
  bool get diagnosticsAvailable => BetaDiagnostics.available;

  @override
  Future<DiagnosticSnapshot> readDiagnostics() => BetaDiagnostics.read();

  @override
  Future<JsonMap?> smartPause() async => service?.getSmartPauseDiagnostics();

  @override
  Future<JsonMap> runtime() async {
    if (!coreController.isCompleted) {
      return {'available': false, 'reason': 'core_not_ready'};
    }
    final onlyProxy = globalState.container
        .read(appSettingProvider)
        .onlyStatisticsProxy;
    final (insights, traffic) = await (
      coreController.getDashboardInsights('runtime rules'),
      coreController.getDashboardTrafficSnapshot(onlyProxy),
    ).wait;
    return {
      'dashboardInsights': insights,
      'onlyStatisticsProxy': onlyProxy,
      'traffic': traffic?.traffic.toJson(),
      'totalTraffic': traffic?.totalTraffic.toJson(),
    };
  }

  @override
  Future<JsonMap> probeNetwork() async {
    if (service == null) {
      return {'available': false, 'reason': 'service_unavailable'};
    }
    final chains = <String, List<String>>{};
    final probe = NetworkDiagnosticsSession(
      listConnections: connections,
      coreCountryLookup: (ip) async =>
          (await coreController.getCountryCode(ip))?.countryCode,
      onRoute: (target, route) => chains[target] = route,
    );
    final fence = await service!.freshSettingsFence();
    final proxy = fence?.state == 'RUNNING';
    final port = fence?.vpn?['port'];
    if (fence == null || (proxy && (port is! int || port <= 0))) {
      return {'available': false, 'reason': 'Unconfirmed VPN route'};
    }
    await probe.refresh(
      mixedPort: proxy ? port : null,
      routeChange: false,
      reason: 'mcp',
    );
    return {
      'viaProxy': proxy,
      'targets': {
        for (final s in probe.store.states.values)
          s.target.name: {
            'latencyMs': s.latencyMs,
            'latencyStatus': s.latencyStatus.name,
            'chains': chains[s.target.name],
            'routeName': s.routeName,
            'routeStatus': s.routeStatus.name,
            'countryCode': s.countryCode,
            'countrySource': s.countrySource.name,
            'countryConfidence': s.countryConfidence.name,
            'egressIp': s.egressIp,
          },
      },
    };
  }

  @override
  Future<List<TrackerInfo>> connections() => coreController.getConnections();

  @override
  Future<List<ExternalProvider>> providers() =>
      coreController.getExternalProviders(requireResponse: true);

  @override
  Future<JsonMap> resources() => resourceUpdates.inspectState();
}
