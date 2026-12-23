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
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_check_region.dart';

part 'media_check_art.dart';
part 'media_check_results.dart';
part 'media_check_controls.dart';
part 'media_check_controls_panel.dart';
part 'media_check_summary.dart';
part 'media_check_inputs.dart';

class ProfileMediaCheckView extends ConsumerStatefulWidget {
  const ProfileMediaCheckView({
    super.key,
    required this.profiles,
    required this.initialProfile,
    this.configLoader = _defaultMediaCheckConfigLoader,

    this.request,
    this.testCacheStore,
  });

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
      if (_checking || (_loading)) return;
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
      _targets = const [];
      _results.clear();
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
    {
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
      final batch =
          fixture ??
          await openManualMediaTarget(
            container: globalState.container,
            profileId: profile.id,
            // The confirmed samples belong to the frozen profile, not this page.
            // Disposal stops dispatch and callbacks via stop, but must not cancel
            // the final queued owner check and write of completed samples.
          );
      if (batch == null) {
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
      if (preparing && current() && !stop.isCompleted) {
        diagnostics.preparationFailed();
      }
      rethrow;
    } finally {
      diagnostics.cancel();
      if (current()) {
        final latest = await _cacheStore.load(source: _source);
        if (current()) {
          setState(() {
            _displayCache(latest);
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
          result: !hasCache ? null : result,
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
      if (row.running) return true;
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
      return _MediaEmptyResultCard(
        title: title,
        message: message,
        filter: _filter,
        hasTargets: _targets.isNotEmpty,
        checked: allRows.isNotEmpty,
        checking: _checking,
        lastCachedAt: _lastCachedAt,
        onClear: cachedCount > 0 && !_checking ? _clearCurrentModeCache : null,
      );
    }

    final schedulerState = ref.watch(healthObservationSchedulerProvider);
    final controls = _MediaCheckControlCard(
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
    const resultList = _MediaResultList.new;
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
}
