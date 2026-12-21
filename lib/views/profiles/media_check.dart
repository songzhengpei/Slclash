import 'dart:async';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/providers/manual_media_target.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:fl_clash/services/providers/provider_readiness_service.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_check_region.dart';

part 'media_check_art.dart';
part 'media_check_results.dart';
part 'media_check_controls.dart';

const bool useR39 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R39');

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
const _resultPanelMaxHeight = 470.0;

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
    return switch (status) {
      'clean' => surge.green,
      'unsupported' || 'blocked' || 'disallowed_isp' => surge.red,
      'failed' || 'timeout' || 'unknown' => surge.orange,
      _ => surge.inactive,
    };
  }

  Color youtubeColor(SurgeTheme surge) {
    return switch (status) {
      'cn_confirmed' || 'cn_inferred' || 'unavailable' => surge.orange,
      'available' => surge.green,
      'failed' || 'timeout' || 'unknown' => surge.orange,
      _ => surge.inactive,
    };
  }
}

extension MediaHTTPSResultColors on MediaHTTPSResult {
  Color statusColor(SurgeTheme surge) {
    if (isGreen) return surge.green;
    if (success > 0) return surge.orange;
    return surge.red;
  }
}

class ProfileMediaCheckView extends ConsumerStatefulWidget {
  const ProfileMediaCheckView({
    super.key,
    required this.profiles,
    required this.initialProfile,
    this.configLoader = _defaultMediaCheckConfigLoader,
    this.renewal = useR39,
    this.request,
    this.testCacheStore,
  });

  final bool renewal;

  final List<Profile> profiles;
  final Profile initialProfile;
  final MediaCheckConfigLoader configLoader;
  final Future<String> Function(
    String name, {
    required int profileId,
    required bool healthOnly,
    required String mode,
  })?
  request;
  @visibleForTesting
  final MediaCheckCacheStore? testCacheStore;

  @override
  ConsumerState<ProfileMediaCheckView> createState() =>
      _ProfileMediaCheckViewState();
}

class _MediaFixtureBatch implements MediaProbeBatch {
  _MediaFixtureBatch(this.view, this.profileId, Iterable<String> targets)
    : names = Set.unmodifiable(targets);

  @override
  MediaProfileSource? get source => null;

  final ProfileMediaCheckView view;
  final int profileId;

  @override
  final Set<String> names;

  @override
  bool current = true;

  @override
  Future<String> check(
    String name,
    String mode, {
    bool Function()? cancelled,
  }) async {
    if (!current || !names.contains(name) || cancelled?.call() == true) {
      return '';
    }
    return view.request!(
      name,
      profileId: profileId,
      healthOnly: mode == 'health',
      mode: mode,
    );
  }

  @override
  Future<bool> verify() async => current;

  @override
  Future<void> close() async {
    current = false;
  }
}

class _ProfileMediaCheckViewState extends ConsumerState<ProfileMediaCheckView> {
  static const _defaultConcurrency = 5;
  static const _maxConcurrency = 10;

  void Function()? _removeGroupsListener;

  late Profile _profile;
  late final _cacheStore = () {
    MediaCheckCacheStore? fixture;
    assert(() {
      if (kDebugMode && widget.configLoader != _defaultMediaCheckConfigLoader) {
        fixture = widget.testCacheStore;
      }
      return true;
    }());
    return fixture ?? MediaCheckCacheStore();
  }();
  MediaProfileSource? _source;
  MediaCheckCache _cache = const MediaCheckCache(entries: {});
  List<_MediaCheckTarget> _targets = const [];
  final Map<String, MediaCheckResult> _results = {};
  final Set<String> _running = {};
  final Set<String> _queued = {};
  var _loading = true;
  var _loadFailed = false;
  var _checking = false;
  var _healthSampling = false;
  Completer<void>? _stop;
  final _paused = false;
  var _generation = 0;
  var _concurrency = _defaultConcurrency;
  var _filter = _MediaCheckFilter.chatGPT;
  var _currentRunTotal = 0;
  var _currentRunDone = 0;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    _restoreConcurrency();
    _loadTargets();
    // Persist the initial profile selection for background health observation
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      globalState.container
          .read(mediaCheckSelectedProfileIdProvider.notifier)
          .select(_profile.id);
    });
    // Refresh targets when groups data updates (e.g. after profile switch)
    final sub = globalState.container.listen(groupsProvider, (_, _) {
      // Preparing the current profile publishes its own group snapshot.
      if (_checking || (widget.renewal && _loading)) return;
      _loadTargets();
    });
    _removeGroupsListener = sub.close;
  }

  Future<void> _restoreConcurrency() async {
    final value = await preferences.getInt(_mediaCheckConcurrencyKey);
    if (value != null && mounted) {
      setState(() {
        _concurrency = value.clamp(1, _maxConcurrency);
      });
    }
  }

  @override
  void dispose() {
    _cancel();
    _generation++;
    _removeGroupsListener?.call();
    super.dispose();
  }

  Future<void> _loadTargets() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _loadFailed = false;
      if (widget.renewal) {
        _targets = const [];
        _results.clear();
      }
      _running.clear();
      _queued.clear();
      _checking = false;
      _healthSampling = false;
      _currentRunDone = 0;
      _currentRunTotal = 0;
    });

    final MediaCheckCache cache;
    final List<Proxy> proxies;
    try {
      _source = null;
      proxies = await _loadRuntimeLeafProxies(generation);
      if (!mounted || generation != _generation) return;
      cache = await _cacheStore.load(source: _source);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      if (!widget.renewal) rethrow;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
      return;
    }
    if (!mounted || generation != _generation) return;
    final targets = [
      for (final proxy in proxies)
        _MediaCheckTarget(profile: _profile, proxy: proxy),
    ];
    final cachedResults = <String, MediaCheckResult>{};
    for (final target in targets) {
      final result = cache.entries[target.key]?.lastResult;
      if (result != null) {
        cachedResults[target.key] = result;
      }
    }
    setState(() {
      _cache = cache;
      _targets = targets;
      _results
        ..clear()
        ..addAll(cachedResults);
      _loading = false;
    });
  }

  Future<List<Proxy>> _loadRuntimeLeafProxies(int generation) async {
    if (widget.renewal) {
      final id = _profile.id;
      if (widget.configLoader != _defaultMediaCheckConfigLoader) {
        return getLeafProxiesFromConfigMap(await widget.configLoader(id));
      }
      final container = globalState.container;
      final actions = container.read(proxiesActionProvider.notifier);
      final identity = actions.captureRuntimeProfileIdentity();
      final listed = await loadMediaCheckNodes(
        profileId: id,
        ensureReady: container
            .read(coreActionProvider.notifier)
            .ensureCoreReady,
        isCurrent: () => mounted && generation == _generation,
        ownsRuntime: () =>
            identity != null &&
            identity.profileId == id &&
            actions.isRuntimeIdentityActive(identity),
        prepareCurrent: identity == null || identity.profileId != id
            ? null
            : () async {
                if (!actions.isRuntimeIdentityCurrent(identity) ||
                    container
                        .read(setupActionProvider.notifier)
                        .hasProtectableVpnSessionNow) {
                  return ProviderReadinessStatus.failed;
                }
                final groupsEmpty =
                    container.read(groupsOwnerProfileIdProvider) != id ||
                    container.read(groupsProvider).isEmpty;
                final result = await actions.ensureCurrentProfileReady(
                  forceApply:
                      groupsEmpty || !actions.isRuntimeIdentityActive(identity),
                );
                return result.status;
              },
        runtimeLoader: coreController.getRuntimeLeafProxies,
        resolveProfile: resolveProfileProxies,
      );
      if (!mounted || generation != _generation || listed.isEmpty) {
        return const [];
      }
      // Readiness can activate a provider. Only the ensuing core capability
      // authorizes the visible names and the owner's cached observations.
      final batch = await openManualMediaTarget(
        container: container,
        profileId: id,
        isListing: () => mounted && generation == _generation,
      );
      if (batch == null) throw StateError('Media source unavailable');
      try {
        if (!await batch.verify() || !mounted || generation != _generation) {
          throw StateError('Media source changed');
        }
        _source = batch.source;
        final nodes = {
          for (final proxy in listed)
            if (batch.names.contains(proxy.name)) proxy.name: proxy,
        };
        for (final name in batch.names) {
          nodes.putIfAbsent(name, () => Proxy(name: name, type: ''));
        }
        return nodes.values.toList(growable: false);
      } finally {
        await batch.close();
      }
    }
    final profileId = _profile.id;
    final currentProfileId = globalState.container.read(
      currentProfileIdProvider,
    );
    if (widget.configLoader != _defaultMediaCheckConfigLoader) {
      return loadProfileLeafProxies(
        profileId: profileId,
        currentProfileId: currentProfileId,
        configLoader: widget.configLoader,
      );
    }
    final batch = await openManualMediaTarget(
      container: globalState.container,
      profileId: profileId,
      isListing: () => mounted && generation == _generation,
    );
    if (batch == null) return const [];
    try {
      final frozen = [
        for (final name in batch.names) Proxy(name: name, type: ''),
      ];
      List<Proxy> ordered;
      try {
        final reference = await resolveProfileProxies(profileId);
        ordered = sortProxiesByReferenceOrder(frozen, reference);
      } catch (_) {
        ordered = frozen;
      }
      if (!await batch.verify() || !mounted || generation != _generation) {
        return const [];
      }
      _source = batch.source;
      return ordered;
    } finally {
      await batch.close();
    }
  }

  /// Update in-memory cache only — no disk I/O, instant.
  void _updateCacheInMemory(
    _MediaCheckTarget target,
    MediaCheckResult result,
    _MediaCheckFilter mode,
  ) {
    final nextCache = mode == _MediaCheckFilter.green
        ? _cache.addHealthResult(
            key: target.key,
            profileId: target.profile.id,
            profileLabel: target.profile.realLabel,
            proxyName: target.proxy.name,
            result: result,
          )
        : _cache.addResult(
            key: target.key,
            profileId: target.profile.id,
            profileLabel: target.profile.realLabel,
            proxyName: target.proxy.name,
            result: result,
            mode: mode.cacheKey,
          );
    _cache = nextCache;
  }

  Future<void> _start({_MediaCheckFilter? mode}) async {
    if (_checking || _targets.isEmpty) return;
    final runMode = mode ?? _filter;
    final generation = ++_generation;
    final profile = _profile;
    final revision = _cacheStore.revision;
    final stop = _stop = Completer<void>();
    bool current() => mounted && generation == _generation;
    setState(() {
      _checking = true;
      _healthSampling = runMode == _MediaCheckFilter.green;
      _currentRunDone = 0;
      _currentRunTotal = _targets.length;
    });
    final diagnostics = ProbeDiagnostics(runMode.cacheKey, automatic: false);
    var preparing = true;
    var failed = false;
    try {
      MediaProbeBatch? fixture;
      assert(() {
        if (kDebugMode &&
            widget.configLoader != _defaultMediaCheckConfigLoader &&
            widget.request != null) {
          fixture = _MediaFixtureBatch(
            widget,
            profile.id,
            _targets.map((target) => target.proxy.name),
          );
        }
        return true;
      }());
      final batch = fixture ?? await openManualMediaTarget(
        container: globalState.container,
        profileId: profile.id,
        // The confirmed samples belong to the frozen profile, not this page.
        // Disposal stops dispatch and callbacks via stop, but must not cancel
        // the final queued owner check and write of completed samples.
      );
      if (batch == null) {
        failed = true;
        if (current() && !stop.isCompleted) diagnostics.preparationFailed();
        return;
      }
      preparing = false;
      try {
        if (!current() || stop.isCompleted || !batch.current) return;
        if (fixture == null && batch.source?.matches(_source) != true) {
          await _loadTargets();
          return;
        }
        final targets = {
          for (final target in _targets)
            if (batch.names.contains(target.proxy.name))
              target.proxy.name: target,
        };
        for (final name in batch.names) {
          targets.putIfAbsent(
            name,
            () => _MediaCheckTarget(
              profile: profile,
              proxy: Proxy(name: name, type: ''),
            ),
          );
        }
        setState(() {
          _targets = targets.values.toList(growable: false);
          _currentRunTotal = _targets.length;
          _queued
            ..clear()
            ..addAll(_targets.map((target) => target.key));
        });
        final stats = MediaProbeStats();
        final outcome = await runMediaProbeBatch(
          diagnostics: diagnostics,
          source: batch.source,
          profileId: profile.id,
          profileLabel: profile.realLabel,
          mode: runMode.cacheKey,
          proxyNames: targets.keys,
          cacheStore: _cacheStore,
          readWorkerCount: (_) async => _concurrency.clamp(1, _maxConcurrency),
          isCurrent: () => batch.current,
          check: (name) => batch.check(
            name,
            runMode.coreMode,
            cancelled: () => stop.isCompleted,
          ),
          verify: batch.verify,
          revision: revision,
          stats: stats,
          stop: stop,
          onStart: (name) => setState(() {
            final key = targets[name]!.key;
            _queued.remove(key);
            _running.add(key);
          }),
          onFinish: (name, result) => setState(() {
            final target = targets[name]!;
            if (result != null) {
              _updateCacheInMemory(target, result, runMode);
              final cached = _cache.entries[target.key]?.lastResult;
              if (cached != null) _results[target.key] = cached;
            }
            _running.remove(target.key);
            _currentRunDone++;
          }),
        );
        StartupTrace.mark(
          'media_check_end',
          extras: {
            'mode': runMode.cacheKey,
            'attempted': stats.attempted,
            'valid': stats.valid,
            'successful': stats.successful,
            'saved': stats.saved ?? false,
            'cancelled': stop.isCompleted,
            'reason': outcome.skipReason ?? 'none',
          },
        );
      } finally {
        await batch.close();
      }
    } catch (_) {
      if (preparing && current() && !stop.isCompleted) diagnostics.preparationFailed();
      failed = true;
    } finally {
      diagnostics.cancel();
      if (current()) {
        MediaCheckCache? latest;
        try {
          latest = await _cacheStore.load(source: _source);
        } catch (_) {
          failed = true;
        }
        if (mounted && generation == _generation) {
          if (failed && !stop.isCompleted &&
              ModalRoute.isCurrentOf(context) == true) {
            globalState.showNotifier(
              Localizations.localeOf(context).languageCode == 'zh'
                  ? '检测未完成，请重试'
                  : 'Check incomplete. Try again.',
            );
          }
          setState(() {
            if (latest != null) _displayCache(latest);
            _checking = false;
            _healthSampling = false;
            _stop = null;
            _running.clear();
            _queued.clear();
          });
        }
      }
    }
  }

  void _cancel() {
    final stop = _stop;
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  void _changeProfile(Profile profile) {
    if (_checking || profile.id == _profile.id) return;
    setState(() {
      _profile = profile;
    });
    _loadTargets();
    // Persist the selected profile for background health observation
    globalState.container
        .read(mediaCheckSelectedProfileIdProvider.notifier)
        .select(profile.id);
  }

  void _changeFilter(_MediaCheckFilter filter) {
    if (_checking || filter == _filter) return;
    setState(() {
      _filter = filter;
    });
  }

  bool _hasModeCache(_MediaCheckTarget target, _MediaCheckFilter mode) {
    final entry = _cache.entries[target.key];
    if (entry == null) return false;
    return entry.hasModeAny(mode.cacheKey);
  }

  bool _isModeExpired(_MediaCheckTarget target, _MediaCheckFilter mode) {
    final entry = _cache.entries[target.key];
    if (entry == null) return true;
    return entry.isModeExpired(mode.cacheKey);
  }

  int? get _lastCachedAt {
    final values = _targets
        .map((target) => _cache.entries[target.key]?.modeTime(_filter.cacheKey))
        .whereType<int>()
        .where((value) => value > 0)
        .toList();
    if (values.isEmpty) return null;
    values.sort();
    return values.last;
  }

  Future<void> _clearCurrentModeCache() async {
    if (_checking) return;
    final targetKeys = _targets.map((target) => target.key).toSet();
    final generation = _generation;
    final saved = await _cacheStore.clear(
      source: _source,
      mode: _filter.cacheKey,
      keys: targetKeys,
    );
    if (!saved || !mounted || generation != _generation) return;
    final latest = await _cacheStore.load(source: _source);
    if (!mounted || generation != _generation) return;
    setState(() => _displayCache(latest));
  }

  void _displayCache(MediaCheckCache cache) {
    _cache = cache;
    _results.clear();
    for (final target in _targets) {
      final result = cache.entries[target.key]?.lastResult;
      if (result != null) _results[target.key] = result;
    }
  }

  List<_MediaCheckRow> get _allRows {
    final rows = <_MediaCheckRow>[];
    for (final target in _targets) {
      final result = _results[target.key];
      final cacheEntry = _cache.entries[target.key];
      final hasCache = _hasModeCache(target, _filter);
      final running = _running.contains(target.key);
      if (!running && (result == null || !hasCache)) continue;
      rows.add(
        _MediaCheckRow(
          target: target,
          result: widget.renewal && !hasCache ? null : result,
          health: cacheEntry?.health ?? const MediaHealthStats.empty(),
          running: running,
          expired: _isModeExpired(target, _filter),
        ),
      );
    }

    // ── Sort ───────────────────────────────────────────────────────────────
    rows.sort((a, b) {
      final aScore = a.rankScore(_filter);
      final bScore = b.rankScore(_filter);
      if (aScore != bScore) return bScore.compareTo(aScore);
      // ── Within-group tiebreaker — per mode ───────────────────────────
      switch (_filter) {
        case _MediaCheckFilter.chatGPT:
          return compareMediaResultTiebreaker(
            mode: 'gpt',
            aResult: a.result,
            aDelay: a.delay,
            aName: a.target.proxy.name,
            bResult: b.result,
            bDelay: b.delay,
            bName: b.target.proxy.name,
          );
        case _MediaCheckFilter.youTubeCN:
          return compareMediaResultTiebreaker(
            mode: 'youtube',
            aResult: a.result,
            aDelay: a.delay,
            aName: a.target.proxy.name,
            bResult: b.result,
            bDelay: b.delay,
            bName: b.target.proxy.name,
          );
        case _MediaCheckFilter.green:
          return a.target.proxy.name.compareTo(b.target.proxy.name);
      }
    });

    return rows;
  }

  List<_MediaCheckRow> _rows(List<_MediaCheckRow> allRows) {
    return allRows.where((row) {
      if (widget.renewal && row.running) return true;
      final result = row.result;
      if (result == null) return true;
      return _filter.matches(result, row.health);
    }).toList();
  }

  _MediaCheckSummary get _summary {
    return _MediaCheckSummary.fromTargets(_targets, _cache);
  }

  int get _cachedCountForMode {
    return _targets.where((target) => _hasModeCache(target, _filter)).length;
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final progress = _currentRunTotal == 0
        ? 0.0
        : _currentRunDone / _currentRunTotal;
    final allRows = _allRows;
    final rows = _rows(allRows);
    final cachedCount = _cachedCountForMode;
    final summary = _summary;
    Widget emptyResults() {
      final l10n = context.appLocalizations;
      final title = _filter.subtitle(context);
      final message = allRows.isEmpty
          ? _targets.isEmpty
                ? l10n.noNodesToCheck
                : l10n.checkResultsAppearHere
          : _filter == _MediaCheckFilter.green
          ? l10n.notEnoughHistory
          : l10n.noFilteredResults(_filter.label(context));
      return widget.renewal
          ? _R39EmptyResultCard(
              title: title,
              message: message,
              filter: _filter,
              hasTargets: _targets.isNotEmpty,
              checked: allRows.isNotEmpty,
              checking: _checking,
              lastCachedAt: _lastCachedAt,
              onClear: cachedCount > 0 && !_checking
                  ? _clearCurrentModeCache
                  : null,
            )
          : _MediaCheckEmptyResultCard(title: title, message: message);
    }

    final schedulerState = ref.watch(healthObservationSchedulerProvider);
    final controls = _MediaCheckControlCard(
      renewal: widget.renewal,
      loadFailed: _loadFailed,
      profiles: widget.profiles,
      profile: _profile,
      filter: _filter,
      loading: _loading,
      checking: _checking,
      paused: _paused,
      targetCount: _targets.length,
      cachedCount: cachedCount,
      runningCount: _running.length,
      concurrency: _concurrency,
      summary: summary,
      observing: schedulerState.enabled,
      observeIntervalLabel: schedulerState.intervalLabel,
      healthSampling: _healthSampling,
      progress: progress,
      onProfileChanged: _checking ? null : _changeProfile,
      onFilterChanged: _checking ? null : _changeFilter,
      onConcurrencyChanged: _checking
          ? null
          : (value) {
              setState(() {
                _concurrency = value;
              });
              preferences.setInt(_mediaCheckConcurrencyKey, value);
            },
      onStart: () {
        _start();
      },
      onCancel: _cancel,
      onObservingChanged: (value) {
        ref.read(healthObservationSchedulerProvider.notifier).setEnabled(value);
      },
      onObserveIntervalTap: _checking
          ? null
          : () {
              final currentInterval = ref
                  .read(healthObservationSchedulerProvider)
                  .intervalMinutes;
              final options = HealthObservationScheduler.observeIntervalOptions;
              final currentIndex = options.indexOf(currentInterval);
              final nextIndex = (currentIndex + 1) % options.length;
              ref
                  .read(healthObservationSchedulerProvider.notifier)
                  .setIntervalMinutes(options[nextIndex]);
            },
      onSummaryFilterChanged: _checking ? null : _changeFilter,
    );
    final title = context.appLocalizations.mediaCheck;
    final resultList = widget.renewal
        ? _R39ResultList.new
        : _MediaCheckResultList.new;
    Widget results() => rows.isEmpty
        ? emptyResults()
        : resultList(
            rows: rows,
            filter: _filter,
            cached: !_checking && cachedCount > 0,
            lastCachedAt: _lastCachedAt,
            onClear: _checking ? null : _clearCurrentModeCache,
          );
    const loading = Center(
      child: Padding(
        padding: EdgeInsets.all(28),
        child: CircularProgressIndicator(),
      ),
    );

    if (widget.renewal) {
      return CommonScaffold(
        title: title,
        appBar: controls._appBar(context, title),
        backgroundColor: surge.background,
        body: Scrollbar(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: controls),
              if (_loading)
                const SliverToBoxAdapter(child: loading)
              else if (_loadFailed)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            Localizations.localeOf(context).languageCode == 'zh'
                                ? '节点读取失败'
                                : 'Could not read nodes',
                            style: context.typography.itemLabel,
                          ),
                        ),
                        TextButton(
                          onPressed: _loadTargets,
                          child: Text(context.appLocalizations.reload),
                        ),
                      ],
                    ),
                  ),
                )
              else
                results(),
            ],
          ),
        ),
      );
    }
    return CommonScaffold(
      title: title,
      backgroundColor: surge.background,
      appBarActions: const [],
      body: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: 112 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              controls,
              const SizedBox(height: 12),
              if (_loading) loading else results(),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaCheckControlCard extends StatelessWidget {
  final bool renewal;
  final bool loadFailed;

  const _MediaCheckControlCard({
    required this.renewal,
    required this.loadFailed,
    required this.profiles,
    required this.profile,
    required this.filter,
    required this.loading,
    required this.checking,
    required this.paused,
    required this.targetCount,
    required this.cachedCount,
    required this.runningCount,
    required this.concurrency,
    required this.summary,
    required this.observing,
    required this.observeIntervalLabel,
    required this.healthSampling,
    required this.progress,
    required this.onProfileChanged,
    required this.onFilterChanged,
    required this.onConcurrencyChanged,
    required this.onStart,
    required this.onCancel,
    required this.onObservingChanged,
    required this.onObserveIntervalTap,
    required this.onSummaryFilterChanged,
  });

  final List<Profile> profiles;
  final Profile profile;
  final _MediaCheckFilter filter;
  final bool loading;
  final bool checking;
  final bool paused;
  final int targetCount;
  final int cachedCount;
  final int runningCount;
  final int concurrency;
  final _MediaCheckSummary summary;
  final bool observing;
  final String observeIntervalLabel;
  final bool healthSampling;
  final double progress;
  final ValueChanged<Profile>? onProfileChanged;
  final ValueChanged<_MediaCheckFilter>? onFilterChanged;
  final ValueChanged<int>? onConcurrencyChanged;
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final ValueChanged<bool> onObservingChanged;
  final VoidCallback? onObserveIntervalTap;
  final ValueChanged<_MediaCheckFilter>? onSummaryFilterChanged;

  @override
  Widget build(BuildContext context) {
    if (renewal) return _buildR39(context);
    final surge = SurgeTheme.of(context);
    return SurgeCard(
      shadow: true,
      backgroundColor: surge.elevatedCard,
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  key: const Key('media-check-header-icon'),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: surge.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: SlIcon(
                    SurgeIcons.mediaCheck,
                    size: 16,
                    color: surge.primary.withValues(alpha: 0.82),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    context.appLocalizations.nodeCheckup,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.mediaCheckTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _MediaCheckRunButton(
                  checking: checking,
                  onTap: loading || targetCount == 0
                      ? null
                      : checking
                      ? onCancel
                      : onStart,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 11,
                child: _ProfileSelector(
                  profiles: profiles,
                  profile: profile,
                  enabled: onProfileChanged != null,
                  onChanged: onProfileChanged,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 9,
                child: _ModeDropdown(
                  value: filter,
                  enabled: onFilterChanged != null,
                  onChanged: onFilterChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Divider(height: 1, color: surge.separator),
          const SizedBox(height: 8),
          _ControlMetricsLine(
            targetCount: targetCount,
            cachedCount: cachedCount,
            concurrency: concurrency,
            runningCount: runningCount,
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: surge.separator),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 22,
                  child: Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: checking
                                ? progress
                                : (cachedCount > 0 ? 1 : 0),
                            minHeight: 5,
                            backgroundColor: surge.textSecondary.withValues(
                              alpha: 0.1,
                            ),
                            color: checking ? surge.primary : surge.green,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        checking
                            ? '${(progress * 100).clamp(0, 100).round()}%'
                            : cachedCount > 0
                            ? context.appLocalizations.cached
                            : context.appLocalizations.notChecked,
                        style: context.typography.badgeLabel.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 96,
                height: 32,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 5),
                  child: Slider(
                    padding: EdgeInsets.zero,
                    value: concurrency.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    onChanged: onConcurrencyChanged == null
                        ? null
                        : (value) => onConcurrencyChanged!(value.round()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Divider(height: 1, color: surge.separator),
          _ObservationControl(
            observing: observing,
            intervalLabel: observeIntervalLabel,
            enabled: !checking,
            onChanged: onObservingChanged,
            onIntervalTap: onObserveIntervalTap,
          ),
          Divider(height: 1, color: surge.separator),
          const SizedBox(height: 10),
          _MediaCheckInlineStats(
            filter: filter,
            summary: summary,
            onChanged: onSummaryFilterChanged,
          ),
        ],
      ),
    );
  }
}

class _ObservationControl extends StatelessWidget {
  const _ObservationControl({
    required this.observing,
    required this.intervalLabel,
    required this.enabled,
    required this.onChanged,
    required this.onIntervalTap,
  });

  final bool observing;
  final String intervalLabel;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onIntervalTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          SlIcon(
            SurgeIcons.monitorHealth,
            size: SurgeIconSize.compact,
            color: surge.green,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.appLocalizations.healthMonitoring,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.controlLabel.copyWith(
                color: observing ? surge.green : surge.textPrimary,
              ),
            ),
          ),
          TextButton(
            onPressed: enabled ? onIntervalTap : null,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: surge.green,
            ),
            child: Text(
              intervalLabel,
              style: context.typography.mediaObservationInterval.copyWith(
                color: observing ? surge.green : surge.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 4),
          SurgeSwitch(value: observing, onChanged: enabled ? onChanged : null),
        ],
      ),
    );
  }
}

class _ProfileSelector extends StatelessWidget {
  const _ProfileSelector({
    required this.profiles,
    required this.profile,
    required this.enabled,
    required this.onChanged,
  });

  final List<Profile> profiles;
  final Profile profile;
  final bool enabled;
  final ValueChanged<Profile>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SoftOsSelectPill<Profile>(
      value: profile,
      semanticLabel: context.appLocalizations.selectProfile,
      items: [
        for (final item in profiles)
          SoftOsSelectItem(value: item, label: item.realLabel),
      ],
      onChanged: enabled ? onChanged : null,
    );
  }
}

class _ModeDropdown extends StatelessWidget {
  const _ModeDropdown({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final _MediaCheckFilter value;
  final bool enabled;
  final ValueChanged<_MediaCheckFilter>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SoftOsSelectPill<_MediaCheckFilter>(
      value: value,
      semanticLabel: context.appLocalizations.selectTestItem,
      popupWidth: 240,
      items: [
        for (final item in _MediaCheckFilter.values)
          SoftOsSelectItem(
            value: item,
            label: item.label(context),
            icon: item.icon,
            subtitle: item.subtitle(context),
          ),
      ],
      onChanged: enabled ? onChanged : null,
    );
  }
}

class _ControlMetricsLine extends StatelessWidget {
  const _ControlMetricsLine({
    required this.targetCount,
    required this.cachedCount,
    required this.concurrency,
    required this.runningCount,
  });

  final int targetCount;
  final int cachedCount;
  final int concurrency;
  final int runningCount;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final items = [
      (context.appLocalizations.nodes, '$targetCount'),
      (context.appLocalizations.cache, '$cachedCount'),
      (context.appLocalizations.concurrency, '$concurrency'),
      if (runningCount > 0) (context.appLocalizations.running, '$runningCount'),
    ];
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          Expanded(
            child: _ControlMetricText(label: items[i].$1, value: items[i].$2),
          ),
          if (i != items.length - 1)
            SizedBox(
              height: 28,
              child: VerticalDivider(
                width: 18,
                thickness: 1,
                color: surge.separator,
              ),
            ),
        ],
      ],
    );
  }
}

class _ControlMetricText extends StatelessWidget {
  const _ControlMetricText({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.typography.mediaControlMetricLabel.copyWith(
            color: surge.textSecondary,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.typography.cardTitle.copyWith(
            color: surge.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _MediaCheckInlineStats extends StatelessWidget {
  const _MediaCheckInlineStats({
    required this.filter,
    required this.summary,
    required this.onChanged,
  });

  final _MediaCheckFilter filter;
  final _MediaCheckSummary summary;
  final ValueChanged<_MediaCheckFilter>? onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Row(
      children: [
        for (var i = 0; i < _MediaCheckFilter.values.length; i++) ...[
          Expanded(
            child: _InlineFilterMetric(
              filter: _MediaCheckFilter.values[i],
              selected: filter == _MediaCheckFilter.values[i],
              value: summary.valueFor(_MediaCheckFilter.values[i]),
              subtitle: summary.subtitleFor(
                context,
                _MediaCheckFilter.values[i],
              ),
              onTap: onChanged == null
                  ? null
                  : () => onChanged!(_MediaCheckFilter.values[i]),
            ),
          ),
          if (i != _MediaCheckFilter.values.length - 1)
            SizedBox(
              height: 46,
              child: VerticalDivider(
                width: 18,
                thickness: 1,
                color: surge.separator,
              ),
            ),
        ],
      ],
    );
  }
}

class _InlineFilterMetric extends StatelessWidget {
  const _InlineFilterMetric({
    required this.filter,
    required this.selected,
    required this.value,
    required this.subtitle,
    required this.onTap,
  });

  final _MediaCheckFilter filter;
  final bool selected;
  final String value;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final color = filter.color(surge);
    final textColor = selected ? color : surge.textPrimary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(surge.radii.input),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SlIcon(filter.icon, size: 14, color: color),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      filter.label(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.mediaFilterTitle.copyWith(
                        color: textColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.mediaFilterSubtitle.copyWith(
                        color: selected
                            ? color.withValues(alpha: 0.82)
                            : surge.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    value,
                    style: context.typography.metric.copyWith(color: color),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaCheckResultList extends StatelessWidget {
  const _MediaCheckResultList({
    required this.rows,
    required this.filter,
    required this.cached,
    required this.lastCachedAt,
    required this.onClear,
  });

  final List<_MediaCheckRow> rows;
  final _MediaCheckFilter filter;
  final bool cached;
  final int? lastCachedAt;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final cacheText = lastCachedAt == null
        ? context.appLocalizations.noCache
        : context.appLocalizations.lastCheckedAt(
            _formatCacheTime(lastCachedAt!),
          );
    return SurgeCard(
      shadow: false,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 1, 10, 1),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    filter.subtitle(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.cardTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
                SoftOsIconButton(
                  icon: SurgeIcons.delete,
                  onPressed: cached ? onClear : null,
                  visualSize: 30,
                  tapSize: 40,
                  iconSize: 15,
                ),
                const SizedBox(width: 4),
                Text(
                  cacheText,
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: surge.separator),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _resultPanelMaxHeight),
            child: Theme(
              data: Theme.of(context).copyWith(
                scrollbarTheme: const ScrollbarThemeData(
                  mainAxisMargin: 8,
                  crossAxisMargin: -8,
                ),
              ),
              child: Scrollbar(
                thumbVisibility: false,
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: surge.separator.withValues(alpha: 0.7),
                  ),
                  itemBuilder: (_, index) =>
                      _MediaCheckResultCard(row: rows[index], filter: filter),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatCacheTime(int milliseconds) {
    final time = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

class _MediaCheckResultCard extends StatelessWidget {
  const _MediaCheckResultCard({required this.row, required this.filter});

  final _MediaCheckRow row;
  final _MediaCheckFilter filter;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final result = row.result;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: EmojiText(
                  row.target.proxy.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.rowTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
              if (row.target.profile.realLabel.isNotEmpty) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 136),
                  child: Text(
                    row.target.profile.realLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: context.typography.chartLabel.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ),
              ],
              if (row.expired) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: surge.orange.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    context.appLocalizations.expired,
                    style: context.typography.badgeLabel.copyWith(
                      color: surge.orange,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (row.running && result == null)
            _PendingResultLine(filter: filter)
          else if (result != null)
            switch (filter) {
              _MediaCheckFilter.chatGPT => _SingleResultLine(
                color: result.chatGPT.statusColor(surge),
                label: result.chatGPT.localizedChatGPTCompactLabel(
                  context.appLocalizations,
                ),
                meta: result.regionText,
                icon: SurgeIcons.gpt,
              ),
              _MediaCheckFilter.youTubeCN => _SingleResultLine(
                color: result.youTube.youtubeColor(surge),
                label: result.youTube.localizedYoutubeCompactLabel(
                  context.appLocalizations,
                ),
                meta: result.youTube.evidence,
                icon: SurgeIcons.youtube,
              ),
              _MediaCheckFilter.green => _HealthResultLine(
                result: result,
                health: row.health,
              ),
            },
        ],
      ),
    );
  }
}

class _SingleResultLine extends StatelessWidget {
  const _SingleResultLine({
    required this.color,
    required this.label,
    required this.meta,
    required this.icon,
  });

  final Color color;
  final String label;
  final String meta;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(surge.radii.metric),
      ),
      child: Row(
        children: [
          SlIcon(icon, color: color, size: 15),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.mediaResultTitle.copyWith(color: color),
            ),
          ),
          if (meta.isNotEmpty)
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: context.typography.chartLabel.copyWith(
                color: surge.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _HealthResultLine extends StatelessWidget {
  const _HealthResultLine({required this.result, required this.health});

  final MediaCheckResult result;
  final MediaHealthStats health;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final color = result.https.statusColor(surge);
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(surge.radii.metric),
      ),
      child: Row(
        children: [
          SlIcon(SurgeIcons.health, color: color, size: SurgeIconSize.inline),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    result.https.compactLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.typography.mediaResultTitle.copyWith(
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  health.localizedLabel(context.appLocalizations),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: context.typography.badgeLabel.copyWith(color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingResultLine extends StatelessWidget {
  const _PendingResultLine({required this.filter});

  final _MediaCheckFilter filter;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final color = filter.color(surge);
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: surge.fill,
        borderRadius: BorderRadius.circular(surge.radii.metric),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.appLocalizations.checking,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.controlLabel.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
          Text(
            filter.label(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: context.typography.badgeLabel.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

class _MediaCheckEmptyResultCard extends StatelessWidget {
  const _MediaCheckEmptyResultCard({
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgeCard(
      shadow: false,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
            child: Text(
              title,
              style: context.typography.cardTitle.copyWith(
                color: surge.textPrimary,
              ),
            ),
          ),
          Divider(height: 1, color: surge.separator),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 14),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: context.typography.supporting.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaCheckRunButton extends StatelessWidget {
  const _MediaCheckRunButton({required this.checking, required this.onTap});

  final bool checking;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgeStatusButton(
      key: const Key('media-check-run-button'),
      isActive: checking,
      activeLabel: context.appLocalizations.stop,
      inactiveLabel: context.appLocalizations.start,
      activeColor: surge.red,
      inactiveColor: surge.primary,
      compact: true,
      height: 28,
      horizontalPadding: 3,
      minWidth: 48,
      scaleMetrics: false,
      textStyle: context.typography.mediaRunButtonLabel,
      onPressed: onTap,
    );
  }
}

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
    return switch (this) {
      _MediaCheckFilter.chatGPT => surge.purple,
      _MediaCheckFilter.youTubeCN => surge.orange,
      _MediaCheckFilter.green => surge.green,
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
