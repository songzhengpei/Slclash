import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart' show service;
import 'package:fl_clash/providers/config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'resource_update_binding.dart';

const _oldDefaultGeoXUrls = <String, String>{
  'mmdb':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb',
  'geoip':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat',
  'geosite':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat',
  'asn':
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/GeoLite2-ASN.mmdb',
};

GeoXUrl migrateResourceUrls(GeoXUrl current) {
  final map = current.toJson();
  final defaults = defaultGeoXUrl.toJson();
  for (final entry in _oldDefaultGeoXUrls.entries) {
    if (map[entry.key] == entry.value) map[entry.key] = defaults[entry.key];
  }
  return GeoXUrl.fromJson(map);
}

// Published only after the lifecycle controller accepts a native snapshot.
final resourceNativeSession = ValueNotifier<Map<String, dynamic>>(const {});

final resourceUpdateSchedulerProvider = Provider.autoDispose<void>((ref) {
  final scheduler = ResourceUpdateScheduler(
    binding: resourceUpdates,
    snapshot: () async => await service?.getSessionSnapshot() ?? const {},
  );
  void reconcile() => scheduler.observe(resourceNativeSession.value);
  ref.onDispose(() {
    resourceNativeSession.removeListener(reconcile);
    scheduler.dispose();
  });
  Future.microtask(() async {
    if (!ref.mounted) return;
    final urls = ref.read(patchClashConfigProvider).geoXUrl;
    final migrated = migrateResourceUrls(urls);
    if (migrated != urls) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(geoXUrl: migrated));
    }
    await resourceUpdates.refreshMode();
    if (!ref.mounted) return;
    resourceNativeSession.addListener(reconcile);
    reconcile();
  });
});

typedef _Session = (int, int);

_Session? _running(Map<String, dynamic> snapshot) {
  final id = snapshot['sessionId'];
  final started = snapshot['startedAt'];
  if (snapshot['state'] != 'RUNNING' ||
      snapshot['smartPaused'] == true ||
      id is! int ||
      id <= 0 ||
      started is! int ||
      started <= 0) {
    return null;
  }
  return (id, started);
}

/// Independent of route visibility and foreground-only UI statistics.
class ResourceUpdateScheduler {
  ResourceUpdateScheduler({
    required this.binding,
    required this.snapshot,
    this.delay = const Duration(seconds: 20),
    this.minRetryDelay = const Duration(minutes: 1),
    this.maxRetryDelay = const Duration(hours: 6),
  }) {
    binding.mode.addListener(_onModeChanged);
  }

  final ResourceUpdateBinding binding;
  final Future<Map<String, dynamic>> Function() snapshot;
  final Duration delay;
  final Duration minRetryDelay;
  final Duration maxRetryDelay;
  Timer? _timer;
  _Session? _session;
  _Session? _checked;
  int _generation = 0;

  void observe(Map<String, dynamic> event) {
    final next = _running(event);
    if (_session == next) return;
    _session = next;
    _schedule();
  }

  void _onModeChanged() {
    if (binding.mode.value != 'off') {
      _checked = null;
    }
    _schedule();
  }

  Duration _clampRetryDelay(Duration raw) {
    if (raw < minRetryDelay) return minRetryDelay;
    if (raw > maxRetryDelay) return maxRetryDelay;
    return raw;
  }

  void _schedule([Duration? wait]) {
    final generation = ++_generation;
    _timer?.cancel();
    _timer = null;
    final session = _session;
    if (session == null || binding.mode.value == 'off' || _checked == session) {
      return;
    }
    bool current() => _generation == generation;
    _timer = Timer(wait ?? delay, () async {
      // Revalidate before dispatch even when the UI missed a native event.
      try {
        final live = _running(await snapshot());
        if (!current() || live != session) return;
        final result = await binding.checkAutomatic(current);
        if (!current() || binding.mode.value == 'off') return;
        if (result.completed && !result.hasDue && result.nextRetryAt == null) {
          _checked = session;
          return;
        }
        if (result.skippedBecauseBusy || result.hasDue) {
          _schedule(minRetryDelay);
          return;
        }
        final retryAt = result.nextRetryAt;
        if (retryAt != null) {
          final nowMs = (result.now ?? DateTime.now()).millisecondsSinceEpoch;
          final remaining = Duration(milliseconds: retryAt - nowMs);
          _schedule(_clampRetryDelay(remaining));
        }
      } catch (_) {
        // No native confirmation or unavailable local storage: fail closed.
      }
    });
  }

  void dispose() {
    binding.mode.removeListener(_onModeChanged);
    _generation++;
    _timer?.cancel();
    _timer = null;
  }
}
