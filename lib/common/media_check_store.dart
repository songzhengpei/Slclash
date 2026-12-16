part of 'media_check_data.dart';

/// The scheduler and every manual page use one writer on the app isolate.
/// A batch keeps only its own probe results, never a writable cache snapshot.
class MediaCheckCacheStore {
  MediaCheckCacheStore() : _writes = _shared;

  @visibleForTesting
  MediaCheckCacheStore.isolated() : _writes = _MediaWrites();

  static final _shared = _MediaWrites();
  final _MediaWrites _writes;

  /// Capture before starting work, so a later clear invalidates old replies.
  int get revision => _writes.revision;

  Future<MediaCheckCache> load() async {
    try {
      return await readLatest();
    } catch (_) {
      return const MediaCheckCache(entries: {});
    }
  }

  Future<MediaCheckCache> readLatest() => _writes.serial(_read);

  /// Seed or reset a complete fixture. Production callers must use deltas.
  @visibleForTesting
  Future<void> save(MediaCheckCache cache) async {
    var assertionsEnabled = false;
    assert(() {
      assertionsEnabled = true;
      return true;
    }());
    if (!kDebugMode || !assertionsEnabled) {
      throw UnsupportedError('Media cache fixtures require debug assertions');
    }
    _writes.invalidateAll();
    if (!await _change(() => true, (_) => cache._enforceCapacity())) {
      throw StateError('Could not seed media check fixture');
    }
  }

  Future<MediaCheckCache> _read() async {
    final confirmed = _writes.beforeFailedWrite;
    if (confirmed != null) return confirmed.purgeExpired();
    return loadForObservation();
  }

  // Strict read for commits. Never replace an unreadable cache with one batch.
  @protected
  Future<MediaCheckCache> loadForObservation() async {
    if (!await preferences.isInit) {
      throw StateError('Media check storage unavailable');
    }
    final raw = await preferences.getString(mediaCheckCacheKey);
    if (raw == null) return const MediaCheckCache(entries: {});
    final data = json.decode(raw) as Map<String, dynamic>;
    if (data['version'] != 2 || data['entries'] is! Map) {
      throw const FormatException('Invalid media check cache');
    }
    final cache = MediaCheckCache.fromJson(data);
    for (final item in cache.entries.entries) {
      final entry = item.value;
      if (entry.key != item.key ||
          entry.key != '${entry.profileId}::${entry.proxyName}') {
        throw const FormatException('Invalid media check identity');
      }
    }
    return cache.purgeExpired()._enforceCapacity();
  }

  @protected
  Future<bool> saveForObservation(MediaCheckCache cache) {
    return preferences.setString(mediaCheckCacheKey, json.encode(cache));
  }

  Future<bool> commit({
    required int revision,
    required String mode,
    required Iterable<MediaCheckResult> results,
    required bool Function() isCurrent,
    Future<bool> Function()? verify,
  }) {
    final batch = List<MediaCheckResult>.of(results);
    return _change(isCurrent, (cache) {
      final entries = Map.of(cache.entries);
      var changed = false;
      for (final result in batch) {
        final id = result.profileId;
        if (id == null || result.name.isEmpty) continue;
        final key = '$id::${result.name}';
        if (!_writes.accepts(mode, key, revision)) continue;
        final entry =
            entries[key] ??
            MediaCheckCacheEntry(
              key: key,
              profileId: id,
              profileLabel: result.profileLabel,
              proxyName: result.name,
              samples: const [],
            );
        if (mode == 'health') {
          entries[key] = entry.addHealthResult(result);
        } else {
          if ((entry.modeTime(mode) ?? 0) > result.checkedAt) continue;
          entries[key] = entry.addModeResult(result, mode);
        }
        changed = true;
      }
      if (!changed) return null;
      return MediaCheckCache(entries: entries)._enforceCapacity();
    }, verify: verify);
  }

  Future<bool> clear({required String mode, required Set<String> keys}) {
    final targets = Set<String>.of(keys);
    _writes.markCleared(mode, targets);
    return _change(
      () => true,
      (cache) => cache.clearModeForKeys(keys: targets, mode: mode),
    );
  }

  Future<bool> _change(
    bool Function() isCurrent,
    MediaCheckCache? Function(MediaCheckCache) update, {
    Future<bool> Function()? verify,
  }) {
    return _writes.serial(() async {
      if (!isCurrent()) return false;
      final MediaCheckCache before;
      try {
        before = await _read();
      } catch (_) {
        return false;
      }
      if (!isCurrent()) return false;
      final next = update(before);
      if (next == null) return false;

      // Retry at the head of the queue only. The candidate is capped at 500
      // entries. Never reapply deltas or retry behind a newer write/clear.
      for (var attempt = 0; attempt < 3 && isCurrent(); attempt++) {
        // Check the Go target after waiting behind other writers. A provider
        // can change without any local profile change, even during a retry.
        if (verify != null) {
          try {
            if (!await verify() || !isCurrent()) return false;
          } catch (_) {
            return false;
          }
        }
        try {
          if (await saveForObservation(next)) {
            _writes.beforeFailedWrite = null;
            return true;
          }
        } catch (_) {
          // A rejected write and a false acknowledgement have the same effect.
        }
        // SharedPreferences updates its memory mirror *before* persistence.
        // Until the next acknowledgement, never read that speculative value.
        _writes.beforeFailedWrite = before;
      }
      return false;
    });
  }
}

class _MediaWrites {
  Future<void>? _tail;
  MediaCheckCache? beforeFailedWrite;
  int revision = 0;

  Future<T> serial<T>(Future<T> Function() task) {
    // Publish a barrier before the task runs, including for a reentrant call.
    // An idle writer must not retain a completed Future from a previous zone.
    final next = (_tail ?? Future<void>.value()).then((_) => task());
    late final Future<void> barrier;
    void release() {
      if (identical(_tail, barrier)) _tail = null;
    }

    // Only this caller sees its error, and a queued successor keeps its turn.
    barrier = next.then<void>(
      (_) => release(),
      onError: (Object _) => release(),
    );
    _tail = barrier;
    return next;
  }

  final _cleared = {
    for (final mode in ['health', 'gpt', 'youtube']) mode: <String, int>{},
  };
  final _floor = <String, int>{};

  void invalidateAll() {
    revision++;
    for (final mode in _cleared.keys) {
      _cleared[mode]!.clear();
      _floor[mode] = revision;
    }
  }

  void markCleared(String mode, Set<String> keys) {
    final marks = _cleared[mode]!;
    revision++;
    for (final key in keys) {
      marks.remove(key);
      marks[key] = revision;
      if (marks.length > maxCacheEntries) {
        // An evicted marker cannot allow a late reply to resurrect its key.
        _floor[mode] = marks.remove(marks.keys.first)!;
      }
    }
  }

  bool accepts(String mode, String key, int start) {
    final marks = _cleared[mode];
    return marks != null &&
        start <= revision &&
        start >= (_floor[mode] ?? 0) &&
        start >= (marks[key] ?? 0);
  }
}
