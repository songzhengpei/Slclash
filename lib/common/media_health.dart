part of 'media_check_data.dart';

// ── MediaHealthSample ──────────────────────────────────────────────────────

class MediaHealthSample {
  const MediaHealthSample({
    required this.checkedAt,
    required this.delay,
    required this.green,
    required this.chatGPT,
  });

  factory MediaHealthSample.fromJson(Map<String, dynamic> json) {
    return MediaHealthSample(
      checkedAt: json['checked-at'] as int? ?? 0,
      delay: json['delay'] as int? ?? -1,
      green: json['green'] as bool? ?? false,
      chatGPT: json['chatgpt'] as bool? ?? false,
    );
  }

  factory MediaHealthSample.fromResult(MediaCheckResult result) {
    return MediaHealthSample(
      checkedAt: result.checkedAt,
      delay: result.https.delay,
      green: result.https.isGreen,
      chatGPT: result.chatGPT.isChatGPTAvailable,
    );
  }

  final int checkedAt;
  final int delay;
  final bool green;
  final bool chatGPT;

  Map<String, dynamic> toJson() {
    return {
      'checked-at': checkedAt,
      'delay': delay,
      'green': green,
      'chatgpt': chatGPT,
    };
  }
}

// ── MediaHealthStats ───────────────────────────────────────────────────────

@immutable
class MediaHealthStats {
  const MediaHealthStats({
    required this.sampleCount,
    required this.greenRate,
    required this.greenStreak,
    required this.chatGPTRate,
    required this.medianDelay,
    required this.score,
    this.recentFiveClean = true,
  });

  const MediaHealthStats.empty()
    : sampleCount = 0,
      greenRate = 0,
      greenStreak = 0,
      chatGPTRate = 0,
      medianDelay = -1,
      score = 0,
      recentFiveClean = true;

  factory MediaHealthStats.fromSamples(
    List<MediaHealthSample> samples, {
    DateTime? now,
  }) {
    final cutoff = (now ?? DateTime.now())
        .subtract(cacheTTLHealth)
        .millisecondsSinceEpoch;
    final recentSamples = samples
        .where((sample) => sample.checkedAt >= cutoff)
        .toList();
    if (recentSamples.isEmpty) return const MediaHealthStats.empty();
    final sorted = recentSamples
      ..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
    final delays =
        sorted
            .where((sample) => sample.delay > 0)
            .map((sample) => sample.delay)
            .toList()
          ..sort();
    final greenCount = sorted.where((sample) => sample.green).length;
    final chatGPTCount = sorted.where((sample) => sample.chatGPT).length;
    var streak = 0;
    for (final sample in sorted.reversed) {
      if (!sample.green) break;
      streak++;
    }
    // Exit mechanism: check if any of the last 5 samples is non-green
    final recentFive = sorted.length >= 5
        ? sorted.sublist(sorted.length - 5)
        : sorted;
    final recentFiveClean = !recentFive.any((s) => !s.green);

    final medianDelay = delays.isEmpty ? -1 : delays[delays.length ~/ 2];
    final greenRate = greenCount / sorted.length;
    final chatGPTRate = chatGPTCount / sorted.length;
    final score =
        (greenRate * 5000).round() +
        math.min(streak, 24) * 120 +
        (chatGPTRate * 1400).round() +
        (medianDelay > 0 ? math.max(0, 1200 - medianDelay).toInt() : 0);
    return MediaHealthStats(
      sampleCount: sorted.length,
      greenRate: greenRate,
      greenStreak: streak,
      chatGPTRate: chatGPTRate,
      medianDelay: medianDelay,
      score: score,
      recentFiveClean: recentFiveClean,
    );
  }

  final int sampleCount;
  final double greenRate;
  final int greenStreak;
  final double chatGPTRate;
  final int medianDelay;
  final int score;
  final bool recentFiveClean;

  bool get hasEnoughHistory => sampleCount >= healthyMinSamples;

  bool get isLowLatency =>
      medianDelay > 0 && medianDelay <= healthyMaxMedianDelay;

  bool get isStableLowLatency =>
      hasEnoughHistory &&
      greenStreak >= healthyMinGreenStreak &&
      greenRate >= healthyMinGreenRate &&
      isLowLatency &&
      recentFiveClean;

  String get label {
    if (sampleCount == 0) return '暂无历史';
    final rate = (greenRate * 100).round();
    final delay = medianDelay > 0 ? ' · ${medianDelay}ms' : '';
    final streak = greenStreak > 0 ? ' · 连绿$greenStreak' : '';
    return '$sampleCount次 · $rate%$delay$streak';
  }

  String localizedLabel(AppLocalizations l10n) {
    if (sampleCount == 0) return l10n.noHistory;
    final rate = (greenRate * 100).round();
    final delay = medianDelay > 0 ? ' · ${medianDelay}ms' : '';
    final streak = greenStreak > 0 ? l10n.greenStreak(greenStreak) : '';
    return l10n.healthHistorySummary(sampleCount, rate, delay, streak);
  }
}
