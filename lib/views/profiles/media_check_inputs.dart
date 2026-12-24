part of 'media_check.dart';

int _regionPriority(String region) {
  if (region.toUpperCase() == 'SG') return 2;
  if (region.toUpperCase() == 'US') return 1;
  return 0;
}

@visibleForTesting
int compareMediaResultTiebreaker({
  required String mode,
  required MediaCheckResult? aResult,
  required int aDelay,
  required String aName,
  required MediaCheckResult? bResult,
  required int bDelay,
  required String bName,
}) {
  if (mode == 'gpt') {
    final bothUnlocked =
        aResult?.chatGPT.isChatGPTAvailable == true &&
        bResult?.chatGPT.isChatGPTAvailable == true;
    if (bothUnlocked && aDelay != bDelay) {
      return aDelay.compareTo(bDelay);
    }
    final aRegion = (aResult?.chatGPT.region ?? '').toUpperCase();
    final bRegion = (bResult?.chatGPT.region ?? '').toUpperCase();
    final aPriority = _regionPriority(aRegion);
    final bPriority = _regionPriority(bRegion);
    if (aPriority != bPriority) return bPriority.compareTo(aPriority);
    if (aRegion != bRegion) return aRegion.compareTo(bRegion);
    return aName.compareTo(bName);
  }

  if (mode == 'youtube') {
    final bothYouTubeCN =
        aResult?.youTube.isYouTubeCN == true &&
        bResult?.youTube.isYouTubeCN == true;
    if (bothYouTubeCN && aDelay != bDelay) {
      return aDelay.compareTo(bDelay);
    }
  }
  return aName.compareTo(bName);
}

// ── Page-local constants ──────────────────────────────────────────────────

const _mediaCheckConcurrencyKey = 'media-check-concurrency-v1';

typedef MediaCheckConfigLoader =
    Future<Map<String, dynamic>> Function(int profileId);

Future<Map<String, dynamic>> _defaultMediaCheckConfigLoader(int profileId) {
  return coreController.getConfig(profileId);
}

// A connected Android service may not have initialized Core yet. Avoid both
// IPC reads until initialization succeeds, including on a retry.
@visibleForTesting
Future<List<Proxy>> loadMediaCheckNodes({
  required int profileId,
  required Future<bool> Function() ensureReady,
  required bool Function() isCurrent,
  required bool Function() ownsRuntime,
  required Future<ProviderReadinessStatus> Function()? prepareCurrent,
  required RuntimeLeafProxiesLoader runtimeLoader,
  required ProfileProxyResolver resolveProfile,
}) async {
  var ready = false;
  for (var attempt = 0; attempt < 2; attempt++) {
    if (attempt > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    if (!isCurrent()) return const [];
    try {
      ready = await ensureReady().timeout(const Duration(seconds: 12));
    } catch (_) {
      ready = false;
    }
    if (!isCurrent()) return const [];
    if (ready) break;
  }
  if (!ready) throw StateError('Core unavailable');

  // Never apply an inactive subscription just to inspect it.
  if (prepareCurrent == null) return resolveProfile(profileId);

  var runtime = const <Proxy>[];
  if (ownsRuntime()) {
    try {
      runtime = await runtimeLoader();
    } catch (_) {
      // Allow one bounded readiness pass below before reporting failure.
    }
    if (!isCurrent()) return const [];
  }
  if (runtime.isEmpty) {
    final status = await prepareCurrent();
    if (!isCurrent()) return const [];
    // A plain file is also directly addressable by the check API. Providers
    // require a live runtime and must never fall back to the raw cache union.
    if (status == ProviderReadinessStatus.noProviders) {
      return resolveProfile(profileId);
    }
    if (status != ProviderReadinessStatus.ready || !ownsRuntime()) {
      throw StateError('Profile not ready');
    }
    runtime = await runtimeLoader();
    if (!isCurrent()) return const [];
    if (runtime.isEmpty) {
      throw StateError('Provider nodes unavailable');
    }
  }
  if (!ownsRuntime()) throw StateError('Runtime profile changed');

  // Provider file entries are only an ordering reference. The check itself
  // looks up provider nodes in the running Core, so keep its exact node set.
  var ordered = runtime;
  if (runtime.length > 1) {
    try {
      ordered = sortProxiesByReferenceOrder(
        runtime,
        await resolveProfile(profileId),
      );
    } catch (_) {
      // The live set remains usable even when the reference cannot be read.
    }
  }
  if (!isCurrent()) return const [];
  if (!ownsRuntime()) throw StateError('Runtime profile changed');
  return ordered;
}

// ── UI color extensions (SurgeTheme-dependent, kept in view layer) ────────

extension MediaCheckItemColors on MediaCheckItem {
  Color statusColor(SurgeTheme surge) {
    final palette = surge.semantic.palette;
    return switch (status) {
      'clean' => palette.latencyGood,
      'unsupported' ||
      'blocked' ||
      'disallowed_isp' ||
      'failed' ||
      'timeout' => palette.latencyFailed,
      'unknown' => palette.latencySlow,
      _ => palette.idle,
    };
  }

  Color youtubeColor(SurgeTheme surge) {
    final palette = surge.semantic.palette;
    return switch (status) {
      'available' => palette.latencyGood,
      'cn_confirmed' || 'cn_inferred' || 'unknown' => palette.latencySlow,
      'unavailable' || 'failed' || 'timeout' => palette.latencyFailed,
      _ => palette.idle,
    };
  }
}

extension MediaHTTPSResultColors on MediaHTTPSResult {
  Color statusColor(SurgeTheme surge) {
    final palette = surge.semantic.palette;
    if (isGreen) return palette.latencyGood;
    if (success > 0) return palette.latencySlow;
    return palette.latencyFailed;
  }
}
