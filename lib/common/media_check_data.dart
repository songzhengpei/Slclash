// Shared media-check data classes.
// Extracted from views/profiles/media_check.dart so that both the page-level
// UI and the app-level HealthObservationScheduler can read/write the same
// cache without circular imports.

import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:flutter/foundation.dart'
    show immutable, kDebugMode, protected, visibleForTesting;
import 'package:intl/intl.dart' show Intl;

part 'media_check_reply.dart';
part 'media_check_source.dart';
part 'media_check_store.dart';
part 'media_health.dart';
part 'media_results.dart';

// ── Constants ──────────────────────────────────────────────────────────────

const mediaCheckCacheKey = 'media-check-cache-v2';
const healthyMinSamples = 3;
const healthyMinGreenStreak = 3;
const healthyMinGreenRate = 0.85;
const healthyMaxMedianDelay = 800;
const cacheTTLSuccess = Duration(hours: 48);
const cacheTTLUnknown = Duration(hours: 24);
const cacheTTLError = Duration(hours: 6);
const cacheTTLHealth = Duration(days: 7);
const maxCacheEntries = 500;
const observeCooldownDuration = Duration(hours: 24);
const observeSlowDelayThreshold = 1500;
const observeConsecutiveBadLimit = 3;
const observeRecentWindow = 5;
const observeRecentBadLimit = 4;

// ── Helpers ────────────────────────────────────────────────────────────────

String firstNonEmptyStr(String first, String second) {
  return first.isNotEmpty ? first : second;
}

bool _isBadOrSlowHealthSample(MediaHealthSample sample) {
  return !sample.green ||
      sample.delay <= 0 ||
      sample.delay > observeSlowDelayThreshold;
}

// ── MediaCheckObserveSettings ──────────────────────────────────────────────

class MediaCheckObserveSettings {
  static const defaultIntervalMinutes = 60;

  static int normalizeInterval(Object? value) =>
      value is int && intervalOptions.contains(value)
      ? value
      : defaultIntervalMinutes;

  const MediaCheckObserveSettings({
    this.enabled = false,
    this.intervalMinutes = defaultIntervalMinutes,
    this.lastRunAt = 0,
  });

  factory MediaCheckObserveSettings.fromJson(Map<String, dynamic> json) {
    return MediaCheckObserveSettings(
      enabled: json['enabled'] as bool? ?? false,
      intervalMinutes: normalizeInterval(json['interval-minutes']),
      lastRunAt: json['last-run-at'] as int? ?? 0,
    );
  }

  static List<int> get intervalOptions =>
      kDebugMode ? const [2, 20, 40, 60, 120] : const [20, 40, 60, 120];

  final bool enabled;
  final int intervalMinutes;
  final int lastRunAt;

  bool get isDue {
    if (lastRunAt <= 0) return true;
    final elapsed = DateTime.now().millisecondsSinceEpoch - lastRunAt;
    return elapsed >= Duration(minutes: intervalMinutes).inMilliseconds;
  }

  String get intervalLabel {
    if (intervalMinutes < 60) return '${intervalMinutes}m';
    final hours = intervalMinutes ~/ 60;
    return '${hours}h';
  }

  MediaCheckObserveSettings copyWith({
    bool? enabled,
    int? intervalMinutes,
    int? lastRunAt,
  }) {
    return MediaCheckObserveSettings(
      enabled: enabled ?? this.enabled,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      lastRunAt: lastRunAt ?? this.lastRunAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      'interval-minutes': intervalMinutes,
      'last-run-at': lastRunAt,
    };
  }
}

// ── MediaCheckCache ────────────────────────────────────────────────────────

class MediaCheckCache {
  const MediaCheckCache({required this.entries});

  factory MediaCheckCache.fromJson(Map<String, dynamic> json) {
    final entries = <String, MediaCheckCacheEntry>{};
    final rawEntries = Map<String, dynamic>.from(
      json['entries'] as Map? ?? const {},
    );
    for (final entry in rawEntries.entries) {
      entries[entry.key] = MediaCheckCacheEntry.fromJson(
        Map<String, dynamic>.from(entry.value as Map? ?? const {}),
      );
    }
    return MediaCheckCache(entries: entries);
  }

  final Map<String, MediaCheckCacheEntry> entries;

  MediaCheckCache addResult({
    required String key,
    required int profileId,
    required String profileLabel,
    required String proxyName,
    required MediaCheckResult result,
    required String mode,
  }) {
    final nextEntries = Map<String, MediaCheckCacheEntry>.from(entries);
    final previous = nextEntries[key];
    nextEntries[key] =
        (previous ??
                MediaCheckCacheEntry(
                  key: key,
                  profileId: profileId,
                  profileLabel: profileLabel,
                  proxyName: proxyName,
                  samples: const [],
                ))
            .addModeResult(result, mode);
    return MediaCheckCache(entries: nextEntries)._enforceCapacity();
  }

  MediaCheckCache addHealthResult({
    required String key,
    required int profileId,
    required String profileLabel,
    required String proxyName,
    required MediaCheckResult result,
  }) {
    final nextEntries = Map<String, MediaCheckCacheEntry>.from(entries);
    final previous = nextEntries[key];
    nextEntries[key] =
        (previous ??
                MediaCheckCacheEntry(
                  key: key,
                  profileId: profileId,
                  profileLabel: profileLabel,
                  proxyName: proxyName,
                  samples: const [],
                ))
            .addHealthResult(result);
    return MediaCheckCache(entries: nextEntries)._enforceCapacity();
  }

  MediaCheckCache clearModeForKeys({
    required Set<String> keys,
    required String mode,
  }) {
    final nextEntries = Map<String, MediaCheckCacheEntry>.from(entries);
    for (final key in keys) {
      final entry = nextEntries[key];
      if (entry == null) continue;
      final nextEntry = entry.clearMode(mode);
      if (nextEntry == null) {
        nextEntries.remove(key);
      } else {
        nextEntries[key] = nextEntry;
      }
    }
    return MediaCheckCache(entries: nextEntries);
  }

  /// Remove expired health samples and entries where every mode is expired and no valid health samples remain.
  MediaCheckCache purgeExpired([DateTime? now]) {
    final currentTime = now ?? DateTime.now();
    final cutoff = currentTime.subtract(cacheTTLHealth).millisecondsSinceEpoch;
    final nextEntries = <String, MediaCheckCacheEntry>{};
    for (final entry in entries.entries) {
      final e = entry.value;
      final validSamples = e.samples
          .where((sample) => sample.checkedAt >= cutoff)
          .toList();
      final nextModeTimes = Map<String, int>.from(e.modeTimes);
      if (nextModeTimes.containsKey('health')) {
        if (validSamples.isEmpty) {
          nextModeTimes.remove('health');
        } else {
          nextModeTimes['health'] = validSamples
              .map((sample) => sample.checkedAt)
              .reduce(math.max);
        }
      }
      final allExpired = nextModeTimes.keys.every(
        (mode) => mode == 'health' ? validSamples.isEmpty : e.isModeExpired(mode),
      );
      if (allExpired && validSamples.isEmpty) {
        continue;
      }
      final samplesChanged = validSamples.length != e.samples.length;
      final healthModeChanged =
          nextModeTimes['health'] != e.modeTimes['health'] ||
          nextModeTimes.containsKey('health') != e.modeTimes.containsKey('health');
      if (!samplesChanged && !healthModeChanged) {
        nextEntries[entry.key] = e;
      } else {
        final healthCleared = validSamples.isEmpty && e.samples.isNotEmpty;
        nextEntries[entry.key] = e.copyWith(
          samples: validSamples,
          modeTimes: nextModeTimes,
          observeCooldownUntil: healthCleared ? 0 : e.observeCooldownUntil,
          observeBadStreak: healthCleared ? 0 : e.observeBadStreak,
          observeSlowStreak: healthCleared ? 0 : e.observeSlowStreak,
          observeLastReason: healthCleared ? '' : e.observeLastReason,
        );
      }
    }
    return MediaCheckCache(entries: nextEntries);
  }

  /// Evict oldest entries when exceeding [maxCacheEntries].
  MediaCheckCache _enforceCapacity() {
    if (entries.length <= maxCacheEntries) return this;
    final sorted = entries.entries.toList()
      ..sort((a, b) {
        int maxTime(Map<String, int> m) =>
            m.values.fold(0, (prev, v) => v > prev ? v : prev);
        return maxTime(a.value.modeTimes).compareTo(maxTime(b.value.modeTimes));
      });
    final nextEntries = Map<String, MediaCheckCacheEntry>.from(entries);
    while (sorted.length > maxCacheEntries) {
      nextEntries.remove(sorted.removeAt(0).key);
    }
    return MediaCheckCache(entries: nextEntries);
  }

  Map<String, dynamic> toJson() {
    return {
      'version': 2,
      'entries': entries.map((key, value) => MapEntry(key, value.toJson())),
    };
  }
}

// ── MediaCheckCacheEntry ───────────────────────────────────────────────────

class MediaCheckCacheEntry {
  const MediaCheckCacheEntry({
    required this.key,
    required this.profileId,
    this.profileOwner,
    required this.profileLabel,
    required this.proxyName,
    required this.samples,
    this.modeTimes = const {},
    this.lastResult,
    this.observeCooldownUntil = 0,
    this.observeBadStreak = 0,
    this.observeSlowStreak = 0,
    this.observeLastReason = '',
  });

  factory MediaCheckCacheEntry.fromJson(Map<String, dynamic> json) {
    return MediaCheckCacheEntry(
      key: json['key'] as String? ?? '',
      profileId: json['profile-id'] as int? ?? 0,
      profileOwner: json['profile-owner'] is String
          ? json['profile-owner'] as String
          : null,
      profileLabel: json['profile-label'] as String? ?? '',
      proxyName: json['proxy-name'] as String? ?? '',
      lastResult: json['last-result'] == null
          ? null
          : MediaCheckResult.fromJson(
              Map<String, dynamic>.from(json['last-result'] as Map),
            ),
      samples: (json['samples'] as List? ?? const [])
          .map(
            (item) => MediaHealthSample.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
      modeTimes: Map<String, int>.from(
        (json['mode-times'] as Map? ?? const {}).map(
          (key, value) => MapEntry('$key', (value as num?)?.toInt() ?? 0),
        ),
      ),
      observeCooldownUntil:
          (json['observe-cooldown-until'] as num?)?.toInt() ?? 0,
      observeBadStreak: (json['observe-bad-streak'] as num?)?.toInt() ?? 0,
      observeSlowStreak: (json['observe-slow-streak'] as num?)?.toInt() ?? 0,
      observeLastReason: json['observe-last-reason'] as String? ?? '',
    );
  }

  final String key;
  final int profileId;
  final String? profileOwner;
  final String profileLabel;
  final String proxyName;
  final MediaCheckResult? lastResult;
  final List<MediaHealthSample> samples;
  final Map<String, int> modeTimes;
  final int observeCooldownUntil;
  final int observeBadStreak;
  final int observeSlowStreak;
  final String observeLastReason;

  MediaCheckCacheEntry addModeResult(MediaCheckResult result, String mode) {
    final latest = math.max(result.checkedAt, lastResult?.checkedAt ?? 0);
    final merged = switch (mode) {
      'gpt' => (lastResult ?? result).copyWith(
        chatGPT: result.chatGPT,
        region: firstNonEmptyStr(
          result.chatGPT.region,
          lastResult?.region ?? '',
        ),
        checkedAt: latest,
      ),
      'youtube' => (lastResult ?? result).copyWith(
        youTube: result.youTube,
        region: firstNonEmptyStr(
          result.youTube.region,
          lastResult?.region ?? '',
        ),
        checkedAt: latest,
      ),
      _ => result,
    };
    return copyWith(
      lastResult: merged,
      modeTimes: {...modeTimes, mode: result.checkedAt},
    );
  }

  MediaCheckCacheEntry addHealthResult(MediaCheckResult result) {
    final sample = MediaHealthSample(
      checkedAt: result.checkedAt,
      delay: result.https.delay,
      green: result.https.isGreen,
      chatGPT: lastResult?.chatGPT.isChatGPTAvailable ?? false,
    );
    // Manual and scheduled health batches may commit in reverse probe order.
    // Preserve both samples and calculate streaks as of the newest probe.
    if (samples.isNotEmpty && samples.last.checkedAt > sample.checkedAt) {
      final ordered = List.of(samples);
      final index = ordered.indexWhere((s) => s.checkedAt > sample.checkedAt);
      ordered.insert(index, sample);
      var replay = copyWith(
        samples: const [],
        observeBadStreak: 0,
        observeSlowStreak: 0,
        observeLastReason: '',
        observeCooldownUntil: 0,
      );
      for (final item in ordered) {
        replay = replay._addSample(
          sample: item,
          lastResult: lastResult ?? result,
          mode: 'health',
        );
      }
      return replay;
    }
    final nextLastResult = lastResult == null
        ? result
        : lastResult!.copyWith(
            https: result.https,
            checkedAt: math.max(lastResult!.checkedAt, result.checkedAt),
          );
    return _addSample(
      sample: sample,
      lastResult: nextLastResult,
      mode: 'health',
    );
  }

  MediaCheckCacheEntry _addSample({
    required MediaHealthSample sample,
    required MediaCheckResult lastResult,
    required String mode,
  }) {
    final cutoff = DateTime.now()
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;
    final nextSamples = [
      ...samples.where((sample) => sample.checkedAt >= cutoff),
      sample,
    ];
    final trimmed = nextSamples.length > 168
        ? nextSamples.sublist(nextSamples.length - 168)
        : nextSamples;
    final isFailure = !sample.green || sample.delay <= 0;
    final isSlow = sample.green && sample.delay > observeSlowDelayThreshold;
    final isHealthy =
        sample.green &&
        sample.delay > 0 &&
        sample.delay <= observeSlowDelayThreshold;
    var nextBadStreak = observeBadStreak;
    var nextSlowStreak = observeSlowStreak;
    var nextCooldownUntil = observeCooldownUntil;
    var nextReason = observeLastReason;

    if (isFailure) {
      nextBadStreak++;
      nextSlowStreak = 0;
      nextReason = 'timeout';
    } else if (isSlow) {
      nextSlowStreak++;
      nextBadStreak = 0;
      nextReason = 'highDelay';
    } else if (isHealthy) {
      nextBadStreak = 0;
      nextSlowStreak = 0;
      nextCooldownUntil = 0;
      nextReason = '';
    }

    final recent = trimmed.length > observeRecentWindow
        ? trimmed.sublist(trimmed.length - observeRecentWindow)
        : trimmed;
    final recentBadOrSlow = recent.where(_isBadOrSlowHealthSample).length;
    final shouldCooldown =
        nextBadStreak >= observeConsecutiveBadLimit ||
        nextSlowStreak >= observeConsecutiveBadLimit ||
        (recent.length >= observeRecentWindow &&
            recentBadOrSlow >= observeRecentBadLimit);
    if (shouldCooldown) {
      nextCooldownUntil =
          sample.checkedAt + observeCooldownDuration.inMilliseconds;
    }

    return MediaCheckCacheEntry(
      key: key,
      profileId: profileId,
      profileOwner: profileOwner,
      profileLabel: profileLabel,
      proxyName: proxyName,
      lastResult: lastResult,
      samples: trimmed,
      modeTimes: {...modeTimes, mode: sample.checkedAt},
      observeCooldownUntil: nextCooldownUntil,
      observeBadStreak: nextBadStreak,
      observeSlowStreak: nextSlowStreak,
      observeLastReason: nextReason,
    );
  }

  bool hasMode(String mode) => modeTime(mode) != null && !isModeExpired(mode);

  /// Has cached data for mode, regardless of expiry.
  bool hasModeAny(String mode) => modeTime(mode) != null;

  /// Whether the cached result for [mode] has exceeded its TTL.
  bool isModeExpired(String mode) {
    final t = modeTime(mode);
    if (t == null || t <= 0) return true;
    final elapsed = DateTime.now().millisecondsSinceEpoch - t;
    return elapsed > _ttlForMode(mode).inMilliseconds;
  }

  Duration _ttlForMode(String mode) {
    if (mode == 'health') return cacheTTLHealth;
    final r = lastResult;
    if (r == null) return cacheTTLError;
    if (mode == 'gpt') {
      return r.chatGPT.isChatGPTAvailable ? cacheTTLSuccess : cacheTTLError;
    }
    if (mode == 'youtube') {
      if (r.youTube.isYouTubeCN) return cacheTTLSuccess;
      if (r.youTube.status == 'available') return cacheTTLSuccess;
      if (r.youTube.status == 'unknown') return cacheTTLUnknown;
      return cacheTTLError;
    }
    return cacheTTLError;
  }

  int? modeTime(String mode) {
    if (mode == 'health') {
      if (samples.isEmpty) return null;
      return samples.map((sample) => sample.checkedAt).reduce(math.max);
    }
    final value = modeTimes[mode];
    return value == null || value <= 0 ? null : value;
  }

  MediaCheckCacheEntry? clearMode(String mode) {
    final nextModeTimes = Map<String, int>.from(modeTimes)..remove(mode);
    final nextSamples = mode == 'health' ? <MediaHealthSample>[] : samples;
    MediaCheckResult? nextResult = lastResult;
    if (nextResult != null) {
      nextResult = switch (mode) {
        'gpt' => nextResult.copyWith(
          chatGPT: const MediaCheckItem(status: 'skipped'),
          region: nextResult.youTube.region,
        ),
        'youtube' => nextResult.copyWith(
          youTube: const MediaCheckItem(status: 'skipped'),
          region: nextResult.chatGPT.region,
        ),
        'health' => nextResult.copyWith(
          https: const MediaHTTPSResult(delay: -1, success: 0, total: 0),
        ),
        _ => nextResult,
      };
    }
    final hasRemainingModes =
        nextModeTimes.isNotEmpty || nextSamples.isNotEmpty;
    if (!hasRemainingModes) return null;
    return copyWith(
      lastResult: nextResult,
      samples: nextSamples,
      modeTimes: nextModeTimes,
      observeCooldownUntil: mode == 'health' ? 0 : observeCooldownUntil,
      observeBadStreak: mode == 'health' ? 0 : observeBadStreak,
      observeSlowStreak: mode == 'health' ? 0 : observeSlowStreak,
      observeLastReason: mode == 'health' ? '' : observeLastReason,
    );
  }

  MediaCheckCacheEntry copyWith({
    MediaCheckResult? lastResult,
    List<MediaHealthSample>? samples,
    Map<String, int>? modeTimes,
    int? observeCooldownUntil,
    int? observeBadStreak,
    int? observeSlowStreak,
    String? observeLastReason,
  }) {
    return MediaCheckCacheEntry(
      key: key,
      profileId: profileId,
      profileOwner: profileOwner,
      profileLabel: profileLabel,
      proxyName: proxyName,
      lastResult: lastResult ?? this.lastResult,
      samples: samples ?? this.samples,
      modeTimes: modeTimes ?? this.modeTimes,
      observeCooldownUntil: observeCooldownUntil ?? this.observeCooldownUntil,
      observeBadStreak: observeBadStreak ?? this.observeBadStreak,
      observeSlowStreak: observeSlowStreak ?? this.observeSlowStreak,
      observeLastReason: observeLastReason ?? this.observeLastReason,
    );
  }

  MediaHealthStats get health => MediaHealthStats.fromSamples(samples);

  bool isObservationCoolingDown([DateTime? now]) {
    if (observeCooldownUntil <= 0) return false;
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return observeCooldownUntil > timestamp;
  }

  Map<String, dynamic> toJson() {
    return {
      'key': key,
      'profile-id': profileId,
      'profile-owner': ?profileOwner,
      'profile-label': profileLabel,
      'proxy-name': proxyName,
      'last-result': lastResult?.toJson(),
      'samples': samples.map((sample) => sample.toJson()).toList(),
      'mode-times': modeTimes,
      'observe-cooldown-until': observeCooldownUntil,
      'observe-bad-streak': observeBadStreak,
      'observe-slow-streak': observeSlowStreak,
      'observe-last-reason': observeLastReason,
    };
  }
}
