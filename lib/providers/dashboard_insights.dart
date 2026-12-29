import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute, kProfileMode;
import 'package:fl_clash/plugins/service.dart' show service;
import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/dashboard_archive.dart';
import 'package:fl_clash/services/overview_traffic_history.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:fl_clash/services/dashboard_archive.dart'
    show DashboardArchive, DashboardSession;

typedef DashboardFields = ({bool runtime, bool ranking, bool rules});
typedef DashboardRank = ({String name, int bytes});
typedef DashboardRules = ({int domain, int ip, int other});
typedef DashboardRuleHits = ({int policy, int direct, int reject, int other});
typedef DashboardTrafficComposition = ({int proxy, int total});

// A single numeric snapshot for the Profile VM service. No timer, connection
// traversal or dependency on the dashboard being visible.
void registerCoreMemoryProbe() {
  if (!kProfileMode) return;
  developer.registerExtension('ext.slclash.coreMemory', (_, _) async {
    try {
      final sample = await coreController
          .getDashboardInsights('memoryBreakdown')
          .timeout(const Duration(seconds: 3));
      if (sample is Map && sample['memoryBytes'] is int) {
        return developer.ServiceExtensionResponse.result(jsonEncode(sample));
      }
    } catch (_) {
      // The remote service may not have initialized yet.
    }
    return developer.ServiceExtensionResponse.result('{"available":false}');
  });
}

String _digest(String yaml) => sha256.convert(utf8.encode(yaml)).toString();

// Hash once per acknowledged document, off the UI thread. A replacement,
// including an identical YAML reinstall, invalidates in-flight samples.
final _installedSessionProvider = Provider.autoDispose<Future<String>?>((ref) {
  final generation = overviewTrafficHistory.sessionGeneration;
  void changed() => ref.invalidateSelf();
  void sessionChanged() {
    if (generation != overviewTrafficHistory.sessionGeneration) changed();
  }

  overviewTrafficHistory.addListener(sessionChanged);
  settingsRuntimeRecord.addListener(changed);
  ref.onDispose(() {
    overviewTrafficHistory.removeListener(sessionChanged);
    settingsRuntimeRecord.removeListener(changed);
  });
  final record = settingsRuntimeRecord.value;
  if (record == null ||
      !overviewTrafficHistory.hasSession ||
      record.config.currentProfileId != ref.watch(currentProfileIdProvider)) {
    return null;
  }
  return compute(_digest, record.yaml);
});

final dashboardNativeSessionProvider = Provider(
  (ref) =>
      () async =>
          await service?.getSessionSnapshot() ?? const <String, dynamic>{},
);

bool _enabled(Ref ref) =>
    ref.watch(appForegroundProvider) &&
    ref.watch(currentPageLabelProvider) == PageLabel.dashboard &&
    ref.watch(isStartProvider) &&
    !ref.watch(isSmartStoppedProvider);

Future<DashboardInsights?> _sampleInstalled(
  Ref ref,
  String field,
  Future<String>? digest,
  Future<Map<String, dynamic>> Function() snapshot,
  Future<DashboardInsights?> Function(String) read,
) async {
  if (digest == null) return null;
  final session = overviewTrafficHistory.session;
  final generation = overviewTrafficHistory.sessionGeneration;
  final record = settingsRuntimeRecord.value;
  bool current() =>
      ref.mounted &&
      generation == overviewTrafficHistory.sessionGeneration &&
      identical(record, settingsRuntimeRecord.value);
  try {
    final sha = await digest;
    if (!current()) return null;
    final native = await snapshot();
    if (!current() ||
        native['state'] != 'RUNNING' ||
        session == null ||
        session.$2 == null ||
        native['sessionId'] != session.$2 ||
        native['startedAt'] != session.$1.millisecondsSinceEpoch) {
      return null;
    }
    final result = await read('$field sha256=$sha');
    return current() ? result : null;
  } catch (_) {
    return null;
  }
}

final dashboardRuleHitsProvider =
    StreamProvider.autoDispose<DashboardRuleHits?>((ref) {
      if (!_enabled(ref) || ref.watch(effectiveModeProvider) != Mode.rule) {
        return Stream.value(null);
      }
      final digest = ref.watch(_installedSessionProvider);
      final output = StreamController<DashboardRuleHits?>();
      if (digest == null) {
        // Runtime document is still settling (e.g. cold resume / tile start);
        // keep loading state until _installedSessionProvider invalidates.
        ref.onDispose(() => unawaited(output.close()));
        return output.stream;
      }
      final snapshot = ref.watch(dashboardNativeSessionProvider);
      final read = ref.watch(dashboardInsightsReaderProvider);
      Timer? timer;
      var epoch = 0;
      void stop() {
        epoch++;
        timer?.cancel();
      }

      Future<void> sample() async {
        final ticket = epoch;
        final value = await _sampleInstalled(
          ref,
          'ruleHits',
          digest,
          snapshot,
          read,
        );
        if (!ref.mounted || ticket != epoch) return;
        output.add(value?.ruleHits);
        timer = Timer(const Duration(seconds: 5), sample);
      }

      ref.onCancel(stop);
      ref.onResume(sample);
      ref.onDispose(() {
        stop();
        unawaited(output.close());
      });
      unawaited(sample());
      return output.stream;
    });

final dashboardTrafficCompositionProvider =
    FutureProvider.autoDispose<DashboardTrafficComposition?>((ref) async {
      if (!_enabled(ref)) return null;
      return (await _sampleInstalled(
        ref,
        'composition',
        ref.watch(_installedSessionProvider),
        ref.watch(dashboardNativeSessionProvider),
        ref.watch(dashboardInsightsReaderProvider),
      ))?.composition;
    });

final dashboardSessionDurationProvider = Provider.autoDispose<Duration?>((ref) {
  if (!_enabled(ref)) return null;
  ref.watch(runTimeProvider);
  final session = overviewTrafficHistory.session;
  if (session == null || session.$2 == null) return null;
  final elapsed = DateTime.now().difference(session.$1);
  return elapsed.isNegative ? Duration.zero : elapsed;
});

class DashboardInsights {
  const DashboardInsights({
    required this.connections,
    this.memoryBytes,
    this.processRssBytes,
    this.tcp = 0,
    this.udp = 0,
    this.ranking = const [],
    this.rules,
    this.ruleHits,
    this.composition,
  });
  final int connections, tcp, udp;
  final int? memoryBytes;
  final int? processRssBytes;
  final List<DashboardRank> ranking;
  final DashboardRules? rules;
  final DashboardRuleHits? ruleHits;
  final DashboardTrafficComposition? composition;

  static DashboardInsights? decode(Object? raw, String fields) {
    if (raw is! Map) return null;
    final count = raw['connections'];
    if (fields.contains('runtime') && (count is! int || count < 0)) return null;
    final connections = count is int && count >= 0 ? count : 0;
    final tcp = raw['tcp'], udp = raw['udp'];
    final memory = raw['memoryBytes'], rss = raw['processRssBytes'];
    final valid =
        tcp is int &&
        udp is int &&
        tcp >= 0 &&
        udp >= 0 &&
        tcp + udp <= connections;
    final ranking = <DashboardRank>[];
    if (raw['ranking'] case final List items) {
      for (final item in items.take(3)) {
        if (item case {
          'name': final String name,
          'bytes': final int bytes,
        } when name.isNotEmpty && bytes >= 0) {
          ranking.add((name: name, bytes: bytes));
        }
      }
    }
    final rules = switch (raw['rules']) {
      {'domain': final int domain, 'ip': final int ip, 'other': final int other}
          when domain >= 0 && ip >= 0 && other >= 0 =>
        (domain: domain, ip: ip, other: other),
      _ => null,
    };
    return DashboardInsights(
      connections: connections,
      memoryBytes: memory is int && memory > 0 ? memory : null,
      processRssBytes: rss is int && rss > 0 ? rss : null,
      tcp: valid ? tcp : 0,
      udp: valid ? udp : 0,
      ranking: ranking,
      rules: rules,
      ruleHits: switch (raw['ruleHits']) {
        {
          'policy': final int p,
          'direct': final int d,
          'reject': final int r,
          'other': final int o,
        }
            when p >= 0 && d >= 0 && r >= 0 && o >= 0 =>
          (policy: p, direct: d, reject: r, other: o),
        _ => null,
      },
      composition: switch (raw['composition']) {
        {'proxy': final int p, 'total': final int t} when p >= 0 && t >= p => (
          proxy: p,
          total: t,
        ),
        _ => null,
      },
    );
  }
}

final dashboardInsightsReaderProvider =
    Provider<Future<DashboardInsights?> Function(String)>(
      (_) =>
          (fields) async => DashboardInsights.decode(
            await coreController.getDashboardInsights(fields),
            fields,
          ),
    );

final dashboardInsightsProvider = StreamProvider.autoDispose
    .family<DashboardInsights?, DashboardFields>((ref, selection) {
      final enabled =
          ref.watch(appForegroundProvider) &&
          ref.watch(currentPageLabelProvider) == PageLabel.dashboard &&
          ref.watch(isStartProvider) &&
          !ref.watch(isSmartStoppedProvider);
      final fields = [
        if (selection.runtime) 'runtime',
        if (selection.ranking) 'ranking',
        if (selection.rules) 'rules',
      ].join(' ');
      if (!enabled || fields.isEmpty) return Stream.value(null);
      final read = ref.watch(dashboardInsightsReaderProvider);
      final stream = StreamController<DashboardInsights?>();
      Timer? timer;
      var epoch = 0;
      var generation = overviewTrafficHistory.sessionGeneration;

      void stop() {
        epoch++;
        timer?.cancel();
      }

      Future<void> sample() async {
        if (!overviewTrafficHistory.hasSession) return;
        final current = epoch;
        DashboardInsights? value;
        try {
          value = await read(fields);
        } catch (_) {
          /* unavailable snapshot */
        }
        if (current != epoch || !ref.mounted) return;
        stream.add(value);
        timer = Timer(const Duration(seconds: 5), sample);
      }

      void sessionChanged() {
        if (generation == overviewTrafficHistory.sessionGeneration) return;
        generation = overviewTrafficHistory.sessionGeneration;
        stop();
        stream.add(null);
        unawaited(sample());
      }

      void start() {
        generation = overviewTrafficHistory.sessionGeneration;
        overviewTrafficHistory.addListener(sessionChanged);
        unawaited(sample());
      }

      void cancel() {
        overviewTrafficHistory.removeListener(sessionChanged);
        stop();
      }

      ref.onCancel(cancel);
      ref.onResume(start);
      ref.onDispose(() {
        cancel();
        unawaited(stream.close());
      });
      start();
      return stream.stream;
    });

typedef DashboardHealth = ({int passed, int failed, int untested, int expired});

class DashboardNodes {
  const DashboardNodes({this.health});
  final DashboardHealth? health;
}

DashboardHealth summarizeDashboardHealth(
  Iterable<String> leaves,
  MediaCheckCache cache,
) {
  final entries = {for (final e in cache.entries.values) e.proxyName: e};
  int passed = 0, failed = 0, untested = 0, expired = 0;
  for (final name in leaves.toSet()) {
    final e = entries[name];
    if (e == null || !e.hasModeAny('health') || e.samples.isEmpty) {
      untested++;
    } else if (e.isModeExpired('health')) {
      expired++;
    } else if (e.health.isStableLowLatency) {
      passed++;
    } else {
      failed++;
    }
  }
  return (passed: passed, failed: failed, untested: untested, expired: expired);
}

// Health reads only the current runtime inventory and its local samples.
// Delay changes and proxy selection do not require a new inventory.
final dashboardHealthProvider = FutureProvider.autoDispose<DashboardNodes?>((
  ref,
) async {
  if (!ref.watch(appForegroundProvider) ||
      ref.watch(currentPageLabelProvider) != PageLabel.dashboard) {
    return null;
  }
  final id = ref.watch(currentProfileIdProvider);
  if (id == null || id != ref.watch(groupsOwnerProfileIdProvider)) return null;
  void changed() {
    if (ref.mounted) ref.invalidateSelf();
  }

  settingsRuntimeRecord.addListener(changed);
  final timer = Timer(const Duration(minutes: 2), changed);
  ref.onDispose(() {
    timer.cancel();
    settingsRuntimeRecord.removeListener(changed);
  });
  final actions = ref.read(proxiesActionProvider.notifier);
  final identity = actions.captureRuntimeProfileIdentity();
  final record = settingsRuntimeRecord.value;
  if (identity == null ||
      identity.profileId != id ||
      record?.config.currentProfileId != id) {
    return null;
  }
  bool current() =>
      ref.mounted &&
      identical(record, settingsRuntimeRecord.value) &&
      actions.isRuntimeIdentityActive(identity);
  if (!current()) return null;
  try {
    final source = await MediaProfileSource.runtime(id, record?.profileOwner);
    if (source == null || !current()) return null;
    final leaves = await coreController.getRuntimeLeafProxies();
    if (!current()) return null;
    if (leaves.isEmpty) return const DashboardNodes();
    final cache = await MediaCheckCacheStore().readLatest(source: source);
    if (!current()) return null;
    return DashboardNodes(
      health: summarizeDashboardHealth(leaves.map((e) => e.name), cache),
    );
  } catch (_) {
    // Missing samples are not failures.
    return null;
  }
});

final dashboardArchiveProvider = FutureProvider.autoDispose<DashboardArchive>((
  ref,
) async {
  final onlyProxy = ref.watch(
    appSettingProvider.select((value) => value.onlyStatisticsProxy),
  );
  ref.watch(appForegroundProvider);
  final sub = dashboardRecorder.changes.stream.listen((_) {
    if (ref.mounted) ref.invalidateSelf();
  });
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(tomorrow.difference(now), ref.invalidateSelf);
  ref.onDispose(() {
    timer.cancel();
    unawaited(sub.cancel());
  });
  return dashboardRecorder.read(onlyProxy);
});
