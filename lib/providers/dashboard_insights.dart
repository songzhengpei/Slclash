import 'dart:async';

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

class DashboardInsights {
  const DashboardInsights({
    required this.connections,
    this.memoryBytes,
    this.tcp = 0,
    this.udp = 0,
    this.ranking = const [],
    this.rules,
  });
  final int connections, tcp, udp;
  final int? memoryBytes;
  final List<DashboardRank> ranking;
  final DashboardRules? rules;

  static DashboardInsights? decode(Object? raw, String fields) {
    if (raw is! Map) return null;
    final count = raw['connections'];
    if (fields.contains('runtime') && (count is! int || count < 0)) return null;
    final connections = count is int && count >= 0 ? count : 0;
    final tcp = raw['tcp'], udp = raw['udp'], rss = raw['memoryBytes'];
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
      memoryBytes: rss is int && rss > 0 ? rss : null,
      tcp: valid ? tcp : 0,
      udp: valid ? udp : 0,
      ranking: ranking,
      rules: rules,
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

typedef DashboardPolicy = ({String name, int? delay});
typedef DashboardHealth = ({int passed, int failed, int untested, int expired});
typedef DashboardSource = ({String name, int count, DateTime? updated});

class DashboardNodes {
  const DashboardNodes({
    this.policies = const [],
    this.providers = const [],
    this.health,
  });
  final List<DashboardPolicy> policies;
  final List<DashboardSource> providers;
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

// Cache the expensive runtime inventory separately from live delay updates.
// Never trigger a profile application, network probe or provider refresh here.
typedef DashboardNodeFields = ({bool health, bool providers});
final _inventory = FutureProvider.autoDispose
    .family<DashboardNodes?, ({int id, DashboardNodeFields fields})>((
      ref,
      input,
    ) async {
      final id = input.id;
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
      final providers = <DashboardSource>[];
      DashboardHealth? health;
      if (input.fields.providers) {
        try {
          final list = await coreController.getExternalProviders(
            requireResponse: true,
          );
          if (!current()) return null;
          for (final item in list.where((p) => p.type == 'Proxy')) {
            providers.add((
              name: item.name,
              count: item.count,
              updated: item.updateAt.year > 1970
                  ? item.updateAt.toLocal()
                  : null,
            ));
          }
        } catch (_) {
          /* Provider list unavailable. */
        }
      }
      if (input.fields.health) {
        try {
          final source = await MediaProfileSource.runtime(
            id,
            record?.profileOwner,
          );
          if (source != null && current()) {
            final leaves = await coreController.getRuntimeLeafProxies();
            if (!current()) return null;
            final cache = await MediaCheckCacheStore().readLatest(
              source: source,
            );
            if (leaves.isNotEmpty) {
              health = summarizeDashboardHealth(
                leaves.map((e) => e.name),
                cache,
              );
            }
          }
        } catch (_) {
          /* Do not infer failed health from missing samples. */
        }
      }
      return current()
          ? DashboardNodes(providers: providers, health: health)
          : null;
    });

final dashboardNodesForProvider = FutureProvider.autoDispose
    .family<DashboardNodes?, DashboardNodeFields>((ref, fields) async {
      if (!ref.watch(appForegroundProvider) ||
          ref.watch(currentPageLabelProvider) != PageLabel.dashboard) {
        return null;
      }
      final id = ref.watch(currentProfileIdProvider);
      if (id == null || id != ref.watch(groupsOwnerProfileIdProvider)) {
        return null;
      }
      final source = _inventory((id: id, fields: fields));
      void changed() {
        ref.invalidate(source);
        ref.invalidateSelf();
      }

      settingsRuntimeRecord.addListener(changed);
      final timer = Timer(const Duration(minutes: 2), changed);
      ref.onDispose(() {
        timer.cancel();
        settingsRuntimeRecord.removeListener(changed);
      });
      final policies = <DashboardPolicy>[];
      for (final group in ref.watch(currentGroupsStateProvider).value.take(3)) {
        final delay = ref.watch(
          delayProvider(proxyName: group.name, testUrl: group.testUrl),
        );
        policies.add((name: group.name, delay: delay == 0 ? null : delay));
      }
      final inventory = await ref.watch(source.future);
      if (inventory == null || !ref.mounted) return null;
      return DashboardNodes(
        policies: policies,
        providers: inventory.providers,
        health: inventory.health,
      );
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
