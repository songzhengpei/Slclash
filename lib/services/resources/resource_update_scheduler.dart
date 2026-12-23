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
  }) {
    binding.mode.addListener(_schedule);
  }

  final ResourceUpdateBinding binding;
  final Future<Map<String, dynamic>> Function() snapshot;
  final Duration delay;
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

  void _schedule() {
    final generation = ++_generation;
    _timer?.cancel();
    final session = _session;
    if (session == null || binding.mode.value == 'off' || _checked == session) {
      return;
    }
    bool current() => _generation == generation;
    _timer = Timer(delay, () async {
      // Revalidate before dispatch even when the UI missed a native event.
      try {
        final live = _running(await snapshot());
        if (!current() || live != session) return;
        await binding.checkAutomatic(current);
        if (current()) _checked = session;
      } catch (_) {
        // No native confirmation or unavailable local storage: fail closed.
      }
    });
  }

  void dispose() {
    binding.mode.removeListener(_schedule);
    _generation++;
    _timer?.cancel();
  }
}
