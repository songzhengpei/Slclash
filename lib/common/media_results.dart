part of 'media_check_data.dart';

// ── MediaCheckResult ───────────────────────────────────────────────────────

class MediaCheckResult {
  const MediaCheckResult({
    required this.name,
    required this.chatGPT,
    required this.youTube,
    required this.https,
    required this.region,
    required this.score,
    required this.checkedAt,
    this.profileId,
    this.profileLabel = '',
  });

  factory MediaCheckResult.fromJson(Map<String, dynamic> json) {
    return MediaCheckResult(
      name: json['name'] as String? ?? '',
      chatGPT: MediaCheckItem.fromJson(
        Map<String, dynamic>.from(json['chatgpt'] as Map? ?? const {}),
      ),
      youTube: MediaCheckItem.fromJson(
        Map<String, dynamic>.from(json['youtube'] as Map? ?? const {}),
      ),
      https: MediaHTTPSResult.fromJson(
        Map<String, dynamic>.from(json['https'] as Map? ?? const {}),
      ),
      region: json['region'] as String? ?? '',
      score: json['score'] as int? ?? 0,
      checkedAt:
          json['checked-at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      profileId: json['profile-id'] as int?,
      profileLabel: json['profile-label'] as String? ?? '',
    );
  }

  factory MediaCheckResult.failed(
    String name,
    String error, {
    int? profileId,
    String profileLabel = '',
  }) {
    return MediaCheckResult(
      name: name,
      profileId: profileId,
      profileLabel: profileLabel,
      chatGPT: MediaCheckItem(status: 'failed', error: error),
      youTube: MediaCheckItem(status: 'failed', error: error),
      https: const MediaHTTPSResult(delay: -1, success: 0, total: 3),
      region: '',
      score: 0,
      checkedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  final String name;
  final int? profileId;
  final String profileLabel;
  final MediaCheckItem chatGPT;
  final MediaCheckItem youTube;
  final MediaHTTPSResult https;
  final String region;
  final int score;
  final int checkedAt;

  String get regionText => region.isEmpty ? chatGPT.region : region;

  MediaCheckResult copyWith({
    int? profileId,
    String? profileLabel,
    MediaCheckItem? chatGPT,
    MediaCheckItem? youTube,
    MediaHTTPSResult? https,
    String? region,
    int? checkedAt,
    int? score,
  }) {
    return MediaCheckResult(
      name: name,
      profileId: profileId ?? this.profileId,
      profileLabel: profileLabel ?? this.profileLabel,
      chatGPT: chatGPT ?? this.chatGPT,
      youTube: youTube ?? this.youTube,
      https: https ?? this.https,
      region: region ?? this.region,
      score: score ?? this.score,
      checkedAt: checkedAt ?? this.checkedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'profile-id': profileId,
      'profile-label': profileLabel,
      'chatgpt': chatGPT.toJson(),
      'youtube': youTube.toJson(),
      'https': https.toJson(),
      'region': region,
      'score': score,
      'checked-at': checkedAt,
    };
  }
}

// ── MediaCheckItem ─────────────────────────────────────────────────────────

enum YouTubePremiumEvidence {
  unavailableMarker,
  pageMarker,
  regionEstimate,
  unknown,
}

class MediaCheckItem {
  const MediaCheckItem({
    required this.status,
    this.region = '',
    this.evidence = '',
    this.premiumAvailable,
    this.error = '',
  });

  factory MediaCheckItem.fromJson(Map<String, dynamic> json) {
    return MediaCheckItem(
      status: json['status'] as String? ?? 'failed',
      region: json['region'] as String? ?? '',
      evidence: json['evidence'] as String? ?? '',
      premiumAvailable: json['premium-available'] as bool?,
      error: json['error'] as String? ?? '',
    );
  }

  final String status;
  final String region;
  final String evidence;
  final bool? premiumAvailable;
  final String error;

  /// Trace and region ranking only. Account access is not tested.
  bool get isChatGPTAvailable => status == 'clean';

  /// Legacy candidate group for sorting and TTL only. Never count it as CN.
  bool get isYouTubeCN =>
      status == 'cn_confirmed' ||
      status == 'cn_inferred' ||
      status == 'unavailable' ||
      region.toUpperCase() == 'CN' ||
      evidence == 'google-cn';

  // Go also emits CN + cn_confirmed for a mention of www.google.cn in the
  // absence of a country field. Preserve the wire sample but separate this hint.
  String? get observedYouTubeRegion {
    final code = region.trim().toUpperCase();
    if (code.isEmpty) return null;
    if (code == 'CN' && (evidence == 'google-cn' || status == 'cn_inferred')) {
      return null;
    }
    return code;
  }

  bool get isYouTubeCNConfirmed =>
      status == 'cn_confirmed' && observedYouTubeRegion == 'CN';

  bool get isYouTubeCNInferred =>
      observedYouTubeRegion == null &&
      (status == 'cn_inferred' ||
          (status == 'cn_confirmed' && evidence == 'google-cn'));

  /// Timeout and transport failure leave reachability unconfirmed.
  bool get hasYouTubePageResponse => switch (status) {
    'available' || 'unavailable' || 'cn_confirmed' || 'unknown' => true,
    _ => false,
  };

  YouTubePremiumEvidence get youTubePremiumEvidence {
    if (status == 'unavailable') {
      return YouTubePremiumEvidence.unavailableMarker;
    }
    if (status == 'available' && evidence == 'page-marker') {
      return YouTubePremiumEvidence.pageMarker;
    }
    if ((status == 'available' || status == 'cn_confirmed') &&
        observedYouTubeRegion != null &&
        premiumAvailable != null) {
      return YouTubePremiumEvidence.regionEstimate;
    }
    return YouTubePremiumEvidence.unknown;
  }

  String _withRegion(String label) {
    final observed = observedYouTubeRegion;
    return observed == null ? label : '$label ($observed)';
  }

  String get chatGPTCompactLabel {
    if (status == 'clean') {
      return region.isEmpty ? '未知' : '地区 $region';
    }
    return switch (status) {
      'blocked' => '阻断',
      'disallowed_isp' || 'unsupported' => '阻断',
      'failed' || 'timeout' || 'unknown' => '超时',
      'skipped' => 'N/A',
      _ => '超时',
    };
  }

  String _youtubePositiveLabel(String country, String unknown, String marker) {
    if (youTubePremiumEvidence == YouTubePremiumEvidence.pageMarker) {
      return marker;
    }
    final observed = observedYouTubeRegion;
    if (observed == null || observed == 'CN') return unknown;
    return '$country $observed';
  }

  String get youtubeCompactLabel {
    return switch (status) {
      'cn_confirmed' || 'cn_inferred' =>
        isYouTubeCNConfirmed
            ? '送中'
            : isYouTubeCNInferred
            ? '疑似送中'
            : _withRegion('未知'),
      'unavailable' => _withRegion('Premium 不可用'),
      'available' => _youtubePositiveLabel('地区', '未知', 'Premium 页面标记'),
      'unknown' => '未知',
      'failed' || 'timeout' => '超时',
      'skipped' => 'N/A',
      _ => '超时',
    };
  }

  String localizedChatGPTCompactLabel(AppLocalizations l10n) {
    if (status == 'clean') {
      return region.isEmpty ? l10n.unknown : '${l10n.country} $region';
    }
    return switch (status) {
      'blocked' || 'disallowed_isp' || 'unsupported' => l10n.blocked,
      'skipped' => 'N/A',
      _ => l10n.timedOut,
    };
  }

  String localizedYoutubeCompactLabel(AppLocalizations l10n) {
    return switch (status) {
      'cn_confirmed' || 'cn_inferred' =>
        isYouTubeCNConfirmed
            ? l10n.routedToChina
            : isYouTubeCNInferred
            ? l10n.possiblyRoutedToChina
            : _withRegion(l10n.unknown),
      'unavailable' => _withRegion('Premium ${l10n.unavailable}'),
      'available' => _youtubePositiveLabel(
        l10n.country,
        l10n.unknown,
        Intl.getCurrentLocale().startsWith('zh')
            ? 'Premium 页面标记'
            : 'Premium page marker',
      ),
      'unknown' => l10n.unknown,
      'skipped' => 'N/A',
      _ => l10n.timedOut,
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'status': status,
      'region': region,
      'evidence': evidence,
      'premium-available': premiumAvailable,
      'error': error,
    };
  }
}

// ── MediaHTTPSResult ───────────────────────────────────────────────────────

class MediaHTTPSResult {
  const MediaHTTPSResult({
    required this.delay,
    required this.success,
    required this.total,
    this.values = const [],
    this.error = '',
  });

  factory MediaHTTPSResult.fromJson(Map<String, dynamic> json) {
    return MediaHTTPSResult(
      delay: json['delay'] as int? ?? -1,
      success: json['success'] as int? ?? 0,
      total: json['total'] as int? ?? 3,
      values: (json['values'] as List? ?? const [])
          .whereType<num>()
          .map((value) => value.toInt())
          .toList(),
      error: json['error'] as String? ?? '',
    );
  }

  final int delay;
  final int success;
  final int total;
  final List<int> values;
  final String error;

  bool get isGreen => total > 0 && success == total && delay > 0;

  int get normalizedDelay => delay > 0 ? delay : 999999;

  String get compactLabel {
    if (delay <= 0) return '$success/$total';
    return '${delay}ms';
  }

  Map<String, dynamic> toJson() {
    return {
      'delay': delay,
      'success': success,
      'total': total,
      'values': values,
      'error': error,
    };
  }
}
