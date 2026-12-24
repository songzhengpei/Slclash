part of 'media_check.dart';

enum _MediaCheckFilter {
  chatGPT(SurgeIcons.gpt),
  youTubeCN(SurgeIcons.youtube),
  green(SurgeIcons.health);

  final IconData icon;

  const _MediaCheckFilter(this.icon);

  String label(BuildContext context) => switch (this) {
    _MediaCheckFilter.chatGPT => 'GPT',
    _MediaCheckFilter.youTubeCN => 'YouTube',
    _MediaCheckFilter.green => context.appLocalizations.health,
  };

  String resultTitle(BuildContext context) => switch (this) {
    _MediaCheckFilter.chatGPT => context.appLocalizations.gptUnlock,
    _MediaCheckFilter.youTubeCN =>
      context.appLocalizations.youtubeRoutedToChina,
    _MediaCheckFilter.green => context.appLocalizations.allGreenLowLatency,
  };

  String subtitle(BuildContext context) => switch (this) {
    _MediaCheckFilter.chatGPT =>
      Localizations.localeOf(context).languageCode == 'zh'
          ? '已识别地区'
          : 'Region found',
    _MediaCheckFilter.youTubeCN =>
      context.appLocalizations.chinaRouteCandidates,
    _MediaCheckFilter.green => context.appLocalizations.historicallyStable,
  };

  String? get badgeLabel {
    return switch (this) {
      _MediaCheckFilter.chatGPT => 'GPT',
      _MediaCheckFilter.youTubeCN => null,
      _MediaCheckFilter.green => null,
    };
  }

  String get coreMode {
    return switch (this) {
      _MediaCheckFilter.chatGPT => 'gpt',
      _MediaCheckFilter.youTubeCN => 'youtube',
      _MediaCheckFilter.green => 'health',
    };
  }

  String get cacheKey {
    return switch (this) {
      _MediaCheckFilter.chatGPT => 'gpt',
      _MediaCheckFilter.youTubeCN => 'youtube',
      _MediaCheckFilter.green => 'health',
    };
  }

  bool matches(MediaCheckResult result, MediaHealthStats? health) {
    return switch (this) {
      _MediaCheckFilter.chatGPT => result.chatGPT.status != 'skipped',
      _MediaCheckFilter.youTubeCN => result.youTube.status != 'skipped',
      _MediaCheckFilter.green => (health?.sampleCount ?? 0) > 0,
    };
  }

  Color color(SurgeTheme surge) {
    final palette = surge.semantic.palette;
    return switch (this) {
      // Warm brown, cool blue or the system accent, shared with the globe.
      _MediaCheckFilter.chatGPT => surge.readableInk(surge.primary, surge.card),
      _MediaCheckFilter.youTubeCN => palette.latencySlow,
      _MediaCheckFilter.green => palette.latencyGood,
    };
  }
}

class _MediaCheckTarget {
  const _MediaCheckTarget({required this.profile, required this.proxy});

  final Profile profile;
  final Proxy proxy;

  String get key => '${profile.id}::${proxy.name}';
}

class _MediaCheckRow {
  const _MediaCheckRow({
    required this.target,
    required this.result,
    required this.health,
    required this.running,
    this.expired = false,
  });

  final _MediaCheckTarget target;
  final MediaCheckResult? result;
  final MediaHealthStats health;
  final bool running;
  final bool expired;

  int get delay => result?.https.normalizedDelay ?? 999999;

  /// Primary grouping only — within-group order is handled by the sort tiebreaker.
  int rankScore(_MediaCheckFilter filter) {
    final r = result;
    if (r == null) return -1;
    return switch (filter) {
      _MediaCheckFilter.chatGPT => r.chatGPT.isChatGPTAvailable ? 200000 : -1,
      _MediaCheckFilter.youTubeCN =>
        r.youTube.isYouTubeCN
            ? 400000
            : r.youTube.status == 'available'
            ? 300000
            : r.youTube.status == 'unknown'
            ? 200000
            : -1,
      _MediaCheckFilter.green =>
        health.isStableLowLatency
            ? 200000 -
                  (health.medianDelay > 0 ? health.medianDelay : 999999).clamp(
                    0,
                    199999,
                  )
            : -(health.medianDelay > 0 ? health.medianDelay : 999999),
    };
  }
}

class _MediaCheckSummary {
  const _MediaCheckSummary({
    required this.total,
    required this.chatGPT,
    required this.youtubeCN,
    required this.green,
    required this.sampled,
  });

  factory _MediaCheckSummary.fromTargets(
    List<_MediaCheckTarget> targets,
    MediaCheckCache cache,
  ) {
    var total = 0;
    var chatGPT = 0;
    var youtubeCN = 0;
    var green = 0;
    final sampled = <_MediaCheckFilter>{};
    for (final target in targets) {
      final entry = cache.entries[target.key];
      final result = entry?.lastResult;
      if (entry == null || result == null) continue;
      total++;
      for (final mode in _MediaCheckFilter.values) {
        if (!sampled.contains(mode) && entry.hasMode(mode.cacheKey)) {
          sampled.add(mode);
        }
      }
      if (entry.hasMode('gpt') &&
          result.chatGPT.isChatGPTAvailable &&
          result.chatGPT.region.trim().isNotEmpty) {
        chatGPT++;
      }
      if (entry.hasMode('youtube') && result.youTube.isYouTubeCNConfirmed) {
        youtubeCN++;
      }
      if (entry.hasMode('health') && entry.health.isStableLowLatency) {
        green++;
      }
    }
    return _MediaCheckSummary(
      total: total,
      chatGPT: chatGPT,
      youtubeCN: youtubeCN,
      green: green,
      sampled: sampled,
    );
  }

  final Set<_MediaCheckFilter> sampled;
  final int total;
  final int chatGPT;
  final int youtubeCN;
  final int green;

  String valueFor(_MediaCheckFilter filter) {
    return switch (filter) {
      _MediaCheckFilter.chatGPT => '$chatGPT',
      _MediaCheckFilter.youTubeCN => '$youtubeCN',
      _MediaCheckFilter.green => '$green',
    };
  }

  String subtitleFor(BuildContext context, _MediaCheckFilter filter) =>
      filter.subtitle(context);
}
