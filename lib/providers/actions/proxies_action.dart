part of '../action.dart';

@Riverpod(keepAlive: true)
class ProxiesAction extends _$ProxiesAction {
  final Map<RuntimeProfileIdentity, Future<void>> _runningUpdateGroups = {};
  final Set<RuntimeProfileIdentity> _dirtyUpdateGroups = {};
  final _attempts = <String, SelectionAttempt>{};
  final PendingProxySelections _pendingSelections = PendingProxySelections();
  final RuntimeProviderProjectionSingleflight<ExternalProvider>
  _providerProjection = RuntimeProviderProjectionSingleflight();
  final Map<RuntimeProfileIdentity, Future<void>> _runningPreheats = {};
  final Set<String> _runtimeLoadingProviderKeys = {};
  int _runtimeEpoch = 0;
  int? _runtimeProfileId;
  RuntimeProfileIdentity? _activeRuntimeIdentity;

  late final ProviderReadinessService<ExternalProvider, Group>
  _providerReadiness = ProviderReadinessService(
    log: (stage, result, elapsed) {
      commonPrint.log(
        '$stage elapsedMs=${elapsed.inMilliseconds} '
        'status=${result?.status.name ?? 'pending'}',
        logLevel:
            result?.status == ProviderReadinessStatus.failed ||
                result?.status == ProviderReadinessStatus.timeout ||
                result?.status == ProviderReadinessStatus.coreUnavailable
            ? LogLevel.warning
            : LogLevel.info,
      );
    },
  );

  @override
  void build() {
    _runtimeProfileId = ref.read(currentProfileIdProvider);
    ref.listen(currentProfileIdProvider, (previous, next) {
      if (previous == next) return;
      _advanceRuntimeProfile(next);
    });
  }

  void _advanceRuntimeProfile(int? profileId, {bool sourceChanged = false}) {
    if (_runtimeProfileId == profileId && !sourceChanged) return;
    if (sourceChanged) {
      ref.read(groupsOwnerProfileIdProvider.notifier).set(null);
      ref.invalidate(computedSelectedCacheProvider);
    }
    _pendingSelections.clear();
    _attempts.clear();
    ref.read(selectionPreviewProvider.notifier).clear();
    ref.read(runtimeSelectionsProvider.notifier).replace(null);
    ref.read(unmirroredSelectionsProvider.notifier).clear();
    _runtimeProfileId = profileId;
    _runtimeEpoch++;
    _activeRuntimeIdentity = null;
    _lastPreheatGroupsRefreshAt = null;
    _dirtyUpdateGroups.clear();
    ref.read(delayDataSourceProvider.notifier).clear();
    for (final key in _runtimeLoadingProviderKeys) {
      ref.read(isUpdatingProvider(key).notifier).value = false;
    }
    _runtimeLoadingProviderKeys.clear();
  }

  void beginRuntimeProfileTransition(int? profileId) {
    if (ref.read(currentProfileIdProvider) == profileId) return;
    _advanceRuntimeProfile(profileId);
  }

  RuntimeProfileIdentity? captureRuntimeProfileIdentity() {
    final profileId = ref.read(currentProfileIdProvider);
    if (_runtimeProfileId != profileId) {
      _advanceRuntimeProfile(profileId);
    }
    if (profileId == null) return null;
    return RuntimeProfileIdentity(profileId: profileId, epoch: _runtimeEpoch);
  }

  bool isRuntimeIdentityCurrent(RuntimeProfileIdentity identity) {
    return isRuntimeProfileIdentityCurrent(
      identity: identity,
      currentProfileId: ref.read(currentProfileIdProvider),
      currentEpoch: _runtimeEpoch,
    );
  }

  bool isRuntimeIdentityActive(RuntimeProfileIdentity identity) {
    return isRuntimeProfileIdentityActive(
      identity: identity,
      activeIdentity: _activeRuntimeIdentity,
      currentProfileId: ref.read(currentProfileIdProvider),
      currentEpoch: _runtimeEpoch,
    );
  }

  Future<bool> activateRuntimeIdentity(
    RuntimeProfileIdentity identity, {
    bool degraded = false,
  }) async {
    if (!isRuntimeIdentityCurrent(identity)) return false;
    _activeRuntimeIdentity = identity;
    ref.read(runtimeSelectionsProvider.notifier).replace(degraded ? const {} : null);
    ref.read(unmirroredSelectionsProvider.notifier).clear();
    // Expire orphaned previews even if the new snapshot is unavailable.
    for (final group in ref.read(selectionPreviewProvider).keys) {
      if (!_attempts.containsKey(group)) {
        ref.read(selectionPreviewProvider.notifier).clear(group);
      }
    }
    // Both callers hold the config lease. Reconcile before replaying taps
    // queued while this profile was still activating.
    await _restoreSelections(identity);
    if (!isRuntimeIdentityActive(identity)) return false;
    final pending = _pendingSelections.takeForActivation(identity);
    for (final selection in pending) {
      if (!isRuntimeIdentityActive(identity)) return false;
      try {
        await _dispatchSelection(selection, insideLease: true);
      } catch (error) {
        commonPrint.log(
          'runtime-selection:activation-replay-failed '
          'profileId=${identity.profileId} group=${selection.groupName} '
          'error=$error',
          logLevel: LogLevel.warning,
        );
      }
    }
    return isRuntimeIdentityActive(identity);
  }

  Future<String?> _ownerFor(int profileId) async {
    try {
      final file = profileOwnerFile(await appPath.homeDirPath, profileId);
      return await profileSourceMutationOwner.readCommitted(profileId, () async {
        await requireSettledProfileSource(await appPath.homeDirPath, profileId);
        return await file.exists() ? await file.readAsString() : null;
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> _mirrorSelections(
    RuntimeProfileIdentity identity,
    String owner,
    Map<String, String> choices,
  ) async {
    if (choices.isEmpty) return;
    await commitConfirmedSelections(
      db: database,
      home: await appPath.homeDirPath,
      profileId: identity.profileId,
      owner: owner,
      choices: choices,
      publish: (selected) => ref.read(profilesProvider.notifier)
          .applyCommittedSelection(identity.profileId, selected),
    );
  }

  Future<void> _restoreSelections(RuntimeProfileIdentity identity) async {
    final channel = service;
    if (channel == null) return;
    try {
      final owner = await _ownerFor(identity.profileId);
      final expected = await channel.freshSettingsFence();
      if (owner == null || expected == null || !isRuntimeIdentityActive(identity)) return;
      final confirmed = await readConfirmedSelections(
        channel: channel,
        profileId: identity.profileId,
        owner: owner,
        expected: expected,
        runtimeConfirmed: (choices) {
          if (isRuntimeIdentityActive(identity)) {
            ref.read(runtimeSelectionsProvider.notifier).replace(choices);
          }
        },
      );
      if (confirmed == null || !isRuntimeIdentityActive(identity)) return;
      try {
        await _mirrorSelections(identity, owner, confirmed);
      } catch (_) {
        if (isRuntimeIdentityActive(identity)) {
          confirmed.forEach(ref.read(unmirroredSelectionsProvider.notifier).show);
        }
        rethrow;
      }
    } catch (_) {
      commonPrint.log('Selection mirror unavailable', logLevel: LogLevel.warning);
    }
  }

  final _switches = ProfileSwitchCoordinator();

  Future<void> switchSelectedProfile(Future<void> frame) async {
    final identity = captureRuntimeProfileIdentity();
    bool current() => ref.mounted && (identity == null
        ? ref.read(currentProfileIdProvider) == null
        : isRuntimeIdentityCurrent(identity));

    Future<bool> initialize() async {
      await frame;
      if (!current()) return false;
      ref.read(providersProvider.notifier).clear();
      ref.read(groupsProvider.notifier).value = const [];
      ref.read(groupsOwnerProfileIdProvider.notifier).set(null);
      ref.read(proxyGroupsSnapshotProvider.notifier).none();
      await hydrateProxyGroupsSnapshot(profileId: identity?.profileId);
      if (identity == null || !current()) return false;
      return ref.read(coreActionProvider.notifier).ensureCoreReady();
    }

    if (identity == null) {
      await initialize();
      return;
    }
    final result = await _switches.select(
      identity,
      current: current,
      initialize: initialize,
      setup: () => ref.read(setupActionProvider.notifier).fullSetup(),
      prepare: (force) => _prepareProfile(forceApply: force, alreadyApplied: !force),
    );
    if (current() && result.error != null &&
        (result.status == ProviderReadinessStatus.failed ||
            result.status == ProviderReadinessStatus.coreUnavailable)) {
      ref.read(proxyGroupsSnapshotProvider.notifier).failed(result.error!);
    }
  }

  Future<ProviderReadinessResult> ensureCurrentProfileReady({
    bool forceApply = false,
    Duration timeout = const Duration(seconds: 10),
  }) {
    return _switches.pending(captureRuntimeProfileIdentity()) ??
        _prepareProfile(forceApply: forceApply, timeout: timeout);
  }

  Future<ProviderReadinessResult> _prepareProfile({
    required bool forceApply,
    bool alreadyApplied = false,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final profileId = ref.read(currentProfileIdProvider);
    final identity = captureRuntimeProfileIdentity();
    var cardRead = _providerReads.latest;
    ref.read(proxyGroupsSnapshotProvider.notifier).refreshing();
    final operation = BetaDiagnostics.begin(DiagnosticOperation.provider);
    if (profileId != null && !coreController.isCompleted) {
      late final bool connected;
      late final bool changed;
      try {
        connected = await ref.read(coreActionProvider.notifier).connectCore();
        changed = !ref.mounted || identity == null || !isRuntimeIdentityCurrent(identity);
      } catch (_) {
        operation.finish(DiagnosticEvent.providerUnavailable);
        rethrow;
      }
      if (changed) {
        operation.finish(DiagnosticEvent.providerCancelled);
        return ProviderReadinessResult(
          status: ProviderReadinessStatus.profileChanged,
          profileId: profileId,
        );
      }
      if (!connected) {
        operation.finish(DiagnosticEvent.providerUnavailable);
        const error = ProviderReadinessCoreUnavailable();
        ref.read(proxyGroupsSnapshotProvider.notifier).failed(error);
        commonPrint.log(
          'provider-readiness:core-unavailable-before-config',
          logLevel: LogLevel.warning,
        );
        return ProviderReadinessResult(
          status: ProviderReadinessStatus.coreUnavailable,
          profileId: profileId,
          error: error,
        );
      }
    }
    final result = await _providerReadiness.ensureCurrentProfileReady(
      diagnostic: operation,
      targetProfileId: profileId,
      currentProfileId: () => identity != null &&
              isRuntimeIdentityCurrent(identity)
          ? identity.profileId
          : null,
      readProviderDefinitions: () async {
        if (profileId == null) return (external: false, proxy: false);
        return readProfileProviderDefinitions(profileId);
      },
      ensureCoreReady: _ensureCoreReadyForDisplay,
      applyProfileForDisplay: () =>
          ref.read(setupActionProvider.notifier).applyProfileForReadiness(),
      syncProviders: () async {
        if (identity == null || !isRuntimeIdentityActive(identity)) {
          throw StateError('Runtime profile is not active');
        }
        cardRead = _providerReads.begin();
        final providers = await coreController.getExternalProviders(
          requireResponse: true,
        );
        _providerReads.requireLatest(cardRead);
        if (!isRuntimeIdentityActive(identity)) {
          throw StateError('Runtime profile activation changed');
        }
        return providers;
      },
      isProxyProvider: (provider) => provider.type.toLowerCase() == 'proxy',
      readGroups: () => _readRuntimeGroups(identity),
      groupsAreValid: _isSnapshotWritableGroups,
      commitReady: (providers, groups) {
        // The readiness service retries a superseded pair within its timeout.
        _providerReads.requireLatest(cardRead);
        return _commitReady(identity, providers, groups);
      },
      epoch: identity?.epoch ?? 0,
      alreadyApplied: alreadyApplied,
      forceApply: !alreadyApplied &&
          (forceApply || identity == null || !isRuntimeIdentityActive(identity)),
      timeout: timeout,
    );
    if (!ref.mounted ||
        ref.read(currentProfileIdProvider) != profileId ||
        (identity != null && !isRuntimeIdentityCurrent(identity))) {
      return result;
    }
    switch (result.status) {
      case ProviderReadinessStatus.ready:
        break;
      case ProviderReadinessStatus.noProviders:
        if (cardRead != _providerReads.latest) break;
        _providerReads.begin();
        ref.read(providersProvider.notifier).clear();
        await updateGroups();
        break;
      case ProviderReadinessStatus.timeout:
        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed(const ProviderReadinessTimeout());
        break;
      case ProviderReadinessStatus.coreUnavailable:
        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed(const ProviderReadinessCoreUnavailable());
        break;
      case ProviderReadinessStatus.failed:
        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed(result.error ?? StateError('Provider readiness failed'));
        break;
      case ProviderReadinessStatus.profileChanged:
        break;
    }
    return result;
  }

  Future<bool> _ensureCoreReadyForDisplay() async {
    return ref.read(coreActionProvider.notifier).ensureCoreReady();
  }

  Future<List<Group>> _readRuntimeGroups(
    RuntimeProfileIdentity? identity,
  ) async {
    if (identity == null || !isRuntimeIdentityActive(identity)) {
      throw StateError('Runtime profile is not active');
    }
    final sortType = ref.read(
      proxiesStyleSettingProvider.select((state) => state.sortType),
    );
    final delayMap = ref.read(delayDataSourceProvider);
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    final selectedMap = ref.read(runtimeSelectionsProvider) ??
        ref.read(currentProfileProvider)?.selectedMap ?? const <String, String>{};
    final groups = await coreController.getProxiesGroups(
      selectedMap: selectedMap,
      sortType: sortType,
      delayMap: delayMap,
      defaultTestUrl: testUrl,
    );
    if (!isRuntimeIdentityActive(identity)) {
      throw StateError('Runtime profile activation changed');
    }
    return groups;
  }

  Future<void> _pruneStaleSelections(
    RuntimeProfileIdentity identity,
    List<Group> groups,
  ) async {
    if (ref.read(runtimeSelectionsProvider) != null ||
        !isRuntimeIdentityActive(identity) ||
        !_isSnapshotWritableGroups(groups)) {
      return;
    }
    final current = _findProfileById(identity.profileId);
    if (current == null ||
        pruneStaleSelectedMap(current.selectedMap, groups) == null) {
      return;
    }
    try {
      final owner = await _ownerFor(identity.profileId);
      if (owner == null || !isRuntimeIdentityActive(identity)) return;
      final removed = await pruneConfirmedSelections(
        db: database,
        home: await appPath.homeDirPath,
        profileId: identity.profileId,
        owner: owner,
        groups: groups,
        publish: (selected) => ref
            .read(profilesProvider.notifier)
            .applyCommittedSelection(identity.profileId, selected),
      );
      if (removed.isNotEmpty) {
        commonPrint.log(
          'selected-map:pruned profileId=${identity.profileId} '
          'removed=${removed.join(',')}',
          logLevel: LogLevel.warning,
        );
      }
    } catch (_) {
      commonPrint.log(
        'selected-map:prune-unavailable profileId=${identity.profileId}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _commitReady(
    RuntimeProfileIdentity? identity,
    List<ExternalProvider> providers,
    List<Group> groups,
  ) async {
    if (identity == null ||
        !isRuntimeIdentityActive(identity) ||
        !_isSnapshotWritableGroups(groups)) {
      return;
    }
    final profileId = identity.profileId;
    ref.read(providersProvider.notifier).value = providers;
    ref.read(groupsProvider.notifier).value = groups;
    ref.read(groupsOwnerProfileIdProvider.notifier).set(profileId);
    ref.read(lastGroupsRefreshAtProvider.notifier).update();
    ref.read(proxyGroupsSnapshotProvider.notifier).fresh();
    await _pruneStaleSelections(identity, groups);
    if (!isRuntimeIdentityActive(identity)) return;
    final profile = _findProfileById(profileId);
    if (profile != null && ref.read(runtimeSelectionsProvider) == null) {
      await _putProxyGroupsSnapshot(profile: profile, groups: groups);
    }
    if (isRuntimeIdentityActive(identity)) {
      _syncComputedSelectedMap(groups);
      schedulePostActivationPreheat(identity);
    }
  }

  bool _groupsEqual(List<Group> a, List<Group> b) => groupsListsEqual(a, b);

  void captureSelectionBaseline(
    RuntimeProfileIdentity identity,
    String groupName,
  ) {
    // The profile itself is now the durable baseline. Start a new preview
    // only when the tap still belongs to the displayed profile.
    if (isRuntimeIdentityCurrent(identity)) {
      ref.read(selectionPreviewProvider.notifier).clear(groupName);
    }
  }

  void _syncComputedSelectedMap(List<Group> groups) {
    if (ref.read(runtimeSelectionsProvider) != null) return;
    final base = ref.read(currentProfileProvider)?.computedSelectedMap ?? {};
    final map = ref
        .read(computedSelectedCacheProvider.notifier)
        .syncFromGroups(groups, base: base);
    ref
        .read(profilesActionProvider.notifier)
        .updateCurrentComputedSelectedMap(map);
  }

  void updateGroupsDebounce({Duration? duration, int? expectedProfileId}) {
    final identity = captureRuntimeProfileIdentity();
    if (identity == null ||
        (expectedProfileId != null &&
            expectedProfileId != identity.profileId)) {
      return;
    }
    scheduleRuntimeProjectionRefresh(
      scheduler: debouncer,
      tag: FunctionTag.updateGroups,
      expectedProfileId: identity.profileId,
      currentProfileId: () => isRuntimeIdentityActive(identity)
          ? identity.profileId
          : null,
      refresh: updateGroups,
      duration: duration,
    );
  }

  void changeProxyDebounce(
    RuntimeProfileIdentity identity,
    String groupName,
    String proxyName, {
    int gen = 0,
  }) {
    _scheduleSelectionDebounce(
      identity: identity,
      groupName: groupName,
      proxyName: proxyName,
      unfix: false,
      gen: gen,
    );
  }

  void restoreSelectorDefault(String groupName) {
    final identity = captureRuntimeProfileIdentity();
    if (identity == null ||
        ref.read(groupsOwnerProfileIdProvider) != identity.profileId ||
        ref.read(groupsProvider).getGroup(groupName)?.type !=
            GroupType.Selector ||
        ref.read(selectedMapProvider)[groupName]?.isNotEmpty != true) {
      return;
    }
    captureSelectionBaseline(identity, groupName);
    ref.read(selectionPreviewProvider.notifier).show(groupName, '');
    _scheduleSelectionDebounce(
      identity: identity,
      groupName: groupName,
      proxyName: '',
      unfix: true,
      restoreDefault: true,
    );
  }

  void unfixProxyDebounce(
    RuntimeProfileIdentity identity,
    String groupName, {
    int gen = 0,
  }) {
    _scheduleSelectionDebounce(
      identity: identity,
      groupName: groupName,
      proxyName: '',
      unfix: true,
      gen: gen,
    );
  }

  void _scheduleSelectionDebounce({
    required RuntimeProfileIdentity identity,
    required String groupName,
    required String proxyName,
    required bool unfix,
    bool restoreDefault = false,
    int gen = 0,
  }) {
    final selection = (
      identity: identity,
      groupName: groupName,
      proxyName: proxyName,
      unfix: unfix,
      gen: gen,
    );
    if (!isRuntimeIdentityCurrent(identity)) return;
    final attempt = SelectionAttempt(
      profileId: identity.profileId,
      group: groupName,
      choice: proxyName,
      restoreDefault: restoreDefault,
      owner: _ownerFor(identity.profileId),
      fence: isRuntimeIdentityActive(identity) ? service?.freshSettingsFence() : null,
    );
    _attempts[groupName] = attempt;
    _pendingSelections.remember(selection);
    debouncer.call(
      proxySelectionDebounceTag(groupName, identity),
      (PendingProxySelection selection) async {
        if (!identical(_attempts[groupName], attempt)) return;
        if (!isRuntimeIdentityActive(identity)) return;
        final latest = _pendingSelections.takeForDispatch(selection);
        if (latest == null) return;
        await _dispatchSelection(latest);
      },
      args: [selection],
    );
  }

  Future<void> _dispatchSelection(
    PendingProxySelection selection, {
    bool insideLease = false,
  }) async {
    final identity = selection.identity;
    final group = selection.groupName;
    final attempt = _attempts[group];
    if (attempt == null || !isRuntimeIdentityActive(identity)) return;
    final operation = BetaDiagnostics.begin(DiagnosticOperation.selection);
    final watch = Stopwatch()..start();
    bool current() => isRuntimeIdentityActive(identity);
    bool latest() => identical(_attempts[group], attempt);
    final channel = service;
    SelectionOutcome outcome = (state: SelectionState.expired, message: '');
    bool canRetryOnFenceBump() {
      if (!current() || !latest()) return false;
      if (ref.read(groupsOwnerProfileIdProvider) != identity.profileId) {
        return false;
      }
      final targetGroup = ref.read(groupsProvider).getGroup(group);
      if (targetGroup == null) return false;
      if (attempt.choice.isEmpty) {
        return targetGroup.type.supportsFixedSelection ||
            (attempt.restoreDefault && targetGroup.type == GroupType.Selector);
      }
      return targetGroup.all.any((p) => p.name == attempt.choice);
    }
    Future<void> apply() async {
      if (!current() || !latest() || channel == null) return;
      ProxyTrace.noteSelectDispatch(
        gen: selection.gen,
        group: group,
        proxy: attempt.choice,
      );
      outcome = await submitSelection(
        attempt: attempt,
        channel: channel,
        current: current,
        latest: latest,
        canRetryOnFenceBump: canRetryOnFenceBump,
        confirmed: (owner, choice) async {
          await _mirrorSelections(identity, owner, {group: choice});
          if (current()) {
            ref.read(unmirroredSelectionsProvider.notifier).clear(group);
          }
        },
        runtimeConfirmed: (choice) => ref
            .read(runtimeSelectionsProvider.notifier)
            .show(group, choice),
        unmirrored: (choice) {
          operation.record(DiagnosticEvent.selectionMirrorFailed);
          ref.read(unmirroredSelectionsProvider.notifier).show(group, choice);
          commonPrint.log('Selection mirror unavailable', logLevel: LogLevel.warning);
        },
      );
    }

    try {
      if (insideLease) {
        await apply();
      } else {
        final gate = ref.read(setupActionProvider.notifier)._runtimeConfigCommitOwner;
        await gate.commit(
          generation: gate.currentGeneration,
          transaction: (_) => apply(),
        );
      }
    } catch (_) {
      outcome = (state: SelectionState.unconfirmed, message: '');
    }
    late final bool finished;
    try {
      finished = ref.read(selectionPreviewProvider.notifier).finish(
        group,
        current: current(),
        latest: latest(),
      );
    } catch (_) {
      operation.finish(DiagnosticEvent.selectionUnconfirmed);
      rethrow;
    }
    if (!finished) {
      operation.cancel();
      return;
    }
    _attempts.remove(group);
    final event = switch (outcome.state) {
      SelectionState.selected => DiagnosticEvent.selectionApplied,
      SelectionState.rejected => DiagnosticEvent.selectionFailed,
      SelectionState.unconfirmed => DiagnosticEvent.selectionUnconfirmed,
      SelectionState.expired => null,
    };
    if (event != null) {
      operation.finish(event, durationMs: watch.elapsedMilliseconds);
    } else {
      operation.cancel();
    }
    final selected = outcome.state == SelectionState.selected;
    final result = selected ? '' : outcome.message.isEmpty
        ? CoreCommandOutcome.unconfirmed
        : outcome.message;
    ProxyTrace.noteSelectCoreAck(gen: selection.gen, group: group, result: result);
    updateGroupsDebounce(expectedProfileId: identity.profileId);
    if (!selected) {
      if (outcome.state != SelectionState.expired || (current() && latest())) {
        globalState.showNotifier(result);
      }
      return;
    }
    if (ref.read(appSettingProvider).closeConnections) {
      await coreController.closeConnections();
    } else {
      await coreController.resetConnections();
    }
    if (!current()) return;
    ref.read(checkIpNumProvider.notifier).add();
    NetworkDiagnosticsRevision.bump(reason: 'selection_success');
  }

  Future<String?> _computeProfileFingerprint(Profile? profile) async {
    if (profile == null) return null;

    final overrides = ref.read(configOverridesProvider);

    Object? canonical(Object? value) {
      if (value is Map) {
        final entries = value.entries.toList()
          ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
        return <String, Object?>{
          for (final entry in entries)
            entry.key.toString(): canonical(entry.value),
        };
      }
      if (value is List) {
        return [for (final item in value) canonical(item)];
      }
      return value;
    }

    // 读取 profile config 文件 SHA-256 作为主依据
    String profileFileSha256 = '';
    try {
      final path = await appPath.getProfilePath(profile.id.toString());
      final file = File(path);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        profileFileSha256 = await compute(_profileBytesFingerprint, bytes);
      }
    } catch (e) {
      commonPrint.log('compute profile file sha256 failed: $e');
    }

    // 绑定脚本时纳入脚本内容哈希，避免修改 JS 脚本后命中过期快照
    String scriptFileSha256 = '';
    if (profile.scriptId != null) {
      try {
        final scriptPath = await appPath.getScriptPath(
          profile.scriptId.toString(),
        );
        final scriptFile = File(scriptPath);
        if (await scriptFile.exists()) {
          final bytes = await scriptFile.readAsBytes();
          scriptFileSha256 = await compute(_profileBytesFingerprint, bytes);
        }
      } catch (e) {
        commonPrint.log('compute script file sha256 failed: $e');
      }
    }

    // 纳入全局覆写与当前订阅覆写（fields + yamlPatch）
    String? scopeKey;
    try {
      scopeKey = await readOverrideScope(profile.id);
    } catch (e) {
      commonPrint.log('compute profile override scope failed: $e');
    }
    final profileOverride = scopeKey == null
        ? null
        : overrides.profiles[scopeKey];
    final overridesStableJson = jsonEncode({
      'global': canonical(overrides.global),
      'scope': scopeKey,
      'profile': profileOverride == null
          ? null
          : canonical(profileOverride.toJson()),
    });
    final overridesSha256 = sha256
        .convert(utf8.encode(overridesStableJson))
        .toString();

    // 纳入全局 + 当前订阅附加规则
    String addedRulesSha256 = '';
    try {
      final addedRules = await database.rulesDao
          .queryAddedRules(profile.id)
          .get();
      final encoded = jsonEncode([
        for (final rule in addedRules) rule.rawValue,
      ]);
      addedRulesSha256 = sha256.convert(utf8.encode(encoded)).toString();
    } catch (e) {
      commonPrint.log('compute added rules sha256 failed: $e');
    }

    // selectedMap 稳定排序后计算 SHA-256
    final selectedEntries = profile.selectedMap.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final selectedMapStableJson = jsonEncode(Map.fromEntries(selectedEntries));
    final selectedMapSha256 = sha256
        .convert(utf8.encode(selectedMapStableJson))
        .toString();

    final parts = <Object?>[
      'snapshot_v$kProxyGroupsSnapshotVersion',
      profile.id,
      profileFileSha256,
      profile.overwriteType.index,
      profile.scriptId ?? 0,
      scriptFileSha256,
      profile.lastUpdateDate?.millisecondsSinceEpoch ?? 0,
      selectedMapSha256,
      overridesSha256,
      addedRulesSha256,
    ];

    return sha256.convert(utf8.encode(parts.join('|'))).toString();
  }

  Profile? _findProfileById(int profileId) {
    for (final profile in ref.read(profilesProvider)) {
      if (profile.id == profileId) return profile;
    }
    return null;
  }

  Future<bool> hydrateProxyGroupsSnapshot({
    int? profileId,
    bool allowStaleOnFingerprintMismatch = false,
  }) async {
    final targetProfileId = profileId ?? ref.read(currentProfileIdProvider);
    if (targetProfileId == null) {
      ref.read(proxyGroupsSnapshotProvider.notifier).none();
      return false;
    }

    // An old read of A must not replace the new projection after A → B → A.
    final epoch = _runtimeEpoch;
    bool current() => ref.mounted && _runtimeEpoch == epoch &&
        ref.read(currentProfileIdProvider) == targetProfileId;
    try {
      final snapshot = await database.proxyGroupsSnapshotsDao.getSnapshot(
        targetProfileId,
      );

      if (!current()) return false;
      if (snapshot == null || snapshot.groups.isEmpty) {
        if (profileId == null) {
          ref.read(proxyGroupsSnapshotProvider.notifier).none();
        }
        return false;
      }

      // Snapshot hydration publishes global projection state, so an explicit
      // target must still be the profile currently selected by the UI.
      if (ref.read(currentProfileProvider)?.id != targetProfileId) {
        return false;
      }

      // version compatibility check
      if (snapshot.snapshotVersion > kProxyGroupsSnapshotVersion) {
        commonPrint.log('snapshot version incompatible, discarding');
        ref.read(proxyGroupsSnapshotProvider.notifier).none();
        return false;
      }

      // fingerprint 校验：不匹配则丢弃 snapshot
      final profile = _findProfileById(targetProfileId);
      if (profile == null) {
        ref.read(proxyGroupsSnapshotProvider.notifier).none();
        return false;
      }
      final currentFingerprint = await _computeProfileFingerprint(profile);
      if (!current()) return false;
      if (snapshot.profileFingerprint == null ||
          snapshot.profileFingerprint != currentFingerprint) {
        commonPrint.log(
          'snapshot fingerprint mismatch: profileId=$targetProfileId, '
          'allowStale=$allowStaleOnFingerprintMismatch',
          logLevel: allowStaleOnFingerprintMismatch
              ? LogLevel.warning
              : LogLevel.info,
        );
        if (!allowStaleOnFingerprintMismatch) {
          return false;
        }
      }

      ref.read(groupsProvider.notifier).value = snapshot.groups;
      ref.read(groupsOwnerProfileIdProvider.notifier).set(targetProfileId);
      ref
          .read(proxyGroupsSnapshotProvider.notifier)
          .stale(updatedAt: snapshot.updatedAt);
      return true;
    } catch (e) {
      commonPrint.log('hydrateProxyGroupsSnapshot failed: $e');
      if (current()) {
        ref.read(proxyGroupsSnapshotProvider.notifier).none();
      }
      return false;
    }
  }

  bool _isSnapshotWritableGroups(List<Group> groups) {
    return groups.isNotEmpty && groups.any((g) => g.all.isNotEmpty);
  }

  Future<bool> _putProxyGroupsSnapshot({
    required Profile profile,
    required List<Group> groups,
  }) async {
    if (!_isSnapshotWritableGroups(groups)) return false;
    final fingerprint = await _computeProfileFingerprint(profile);
    if (fingerprint == null) return false;
    final latestProfile = _findProfileById(profile.id);
    if (latestProfile == null) return false;
    final latestFingerprint = await _computeProfileFingerprint(latestProfile);
    if (latestFingerprint != fingerprint) return false;
    return database.putProfileSnapshotIfExists(
      profileId: profile.id,
      groups: groups,
      profileFingerprint: fingerprint,
    );
  }

  Future<void> updateGroups({RuntimeConfigPostUpdateContext? commitContext}) {
    final profile =
        commitContext?.targetProfile ?? ref.read(currentProfileProvider);
    if (profile == null) {
      commonPrint.log('update-groups:skipped reason=no-profile');
      return Future.value();
    }
    final profileId = profile.id;
    final identity = captureRuntimeProfileIdentity();
    if (identity == null ||
        identity.profileId != profileId ||
        !isRuntimeIdentityActive(identity)) {
      commonPrint.log(
        'update-groups:skipped reason=runtime-not-active profileId=$profileId',
      );
      return Future.value();
    }
    if (commitContext != null) {
      // This refresh is part of an active config commit. It must use its own
      // continuation-aware fallback rather than await a possibly unrelated
      // in-flight refresh that may itself be waiting for config ownership.
      return _updateGroups(
        profile,
        identity: identity,
        commitContext: commitContext,
      );
    }
    final running = _runningUpdateGroups[identity];
    if (running != null) {
      _dirtyUpdateGroups.add(identity);
      commonPrint.log('update-groups:reuse profileId=$profileId');
      return running;
    }
    final future = runTrailingRuntimeRefreshLoop(
      isActive: () => isRuntimeIdentityActive(identity),
      takeDirty: () => _dirtyUpdateGroups.remove(identity),
      refresh: () => _updateGroups(profile, identity: identity),
      onTrailing: () {
        StartupTrace.mark(
          'proxy_groups_trailing_refresh',
          extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
        );
      },
    );
    _runningUpdateGroups[identity] = future;
    future.whenComplete(() {
      if (identical(_runningUpdateGroups[identity], future)) {
        _runningUpdateGroups.remove(identity);
        _dirtyUpdateGroups.remove(identity);
      }
    });
    return future;
  }

  Future<void> _updateGroups(
    Profile targetProfile, {
    required RuntimeProfileIdentity identity,
    RuntimeConfigPostUpdateContext? commitContext,
  }) async {
    final profileId = targetProfile.id;
    final selectedMap = Map<String, String>.from(
      ref.read(runtimeSelectionsProvider) ?? targetProfile.selectedMap,
    );
    bool targetIsCurrent() => isRuntimeIdentityActive(identity);
    final watch = Stopwatch()..start();

    try {
      if (!targetIsCurrent()) return;
      ref.read(proxyGroupsSnapshotProvider.notifier).refreshing();

      commonPrint.log('update-groups:start profileId=$profileId');
      final coreReady = await _ensureCoreReadyForDisplay();
      if (!targetIsCurrent()) return;
      if (!coreReady) {
        final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
        final oldGroups = ref.read(groupsProvider);
        final hasSameProfileOldGroups =
            ownerProfileId == profileId && oldGroups.isNotEmpty;

        if (hasSameProfileOldGroups) {
          StartupTrace.mark(
            'proxy_groups_core_unavailable',
            extras: {'path': 'same_profile_old', 'profileId': profileId},
          );
          ref
              .read(proxyGroupsSnapshotProvider.notifier)
              .failed('connectCore failed');
          return;
        }

        final hydrated = await hydrateProxyGroupsSnapshot(
          profileId: profileId,
          allowStaleOnFingerprintMismatch: true,
        );
        if (!targetIsCurrent()) return;

        if (hydrated) {
          StartupTrace.mark(
            'proxy_groups_core_unavailable',
            extras: {'path': 'stale_snapshot', 'profileId': profileId},
          );
          commonPrint.log(
            'updateGroups connectCore failed, fallback to stale snapshot: profileId=$profileId',
            logLevel: LogLevel.warning,
          );
          ref
              .read(proxyGroupsSnapshotProvider.notifier)
              .failed('connectCore failed');
          return;
        }

        commonPrint.log(
          'updateGroups preserve empty fallback: profileId=$profileId, '
          'reason=connectCore failed, ownerProfileId=$ownerProfileId, '
          'oldGroups=${oldGroups.length}',
          logLevel: LogLevel.warning,
        );
        StartupTrace.mark(
          'proxy_groups_core_unavailable',
          extras: {'path': 'empty', 'profileId': profileId},
        );

        ref
            .read(proxyGroupsSnapshotProvider.notifier)
            .failed('connectCore failed');
        return;
      }
      Future<List<Group>> loadGroups() {
        return retry(
          task: () async {
            final sortType = ref.read(
              proxiesStyleSettingProvider.select((state) => state.sortType),
            );
            final delayMap = ref.read(delayDataSourceProvider);
            final testUrl = ref.read(
              appSettingProvider.select((state) => state.testUrl),
            );
            return coreController.getProxiesGroups(
              selectedMap: selectedMap,
              sortType: sortType,
              delayMap: delayMap,
              defaultTestUrl: testUrl,
            );
          },
          retryIf: (res) => !_isSnapshotWritableGroups(res),
        );
      }

      var groups = await loadGroups();
      if (!targetIsCurrent()) return;
      if (!_isSnapshotWritableGroups(groups) && _switches.pending(identity) == null) {
        final displayOutcome = await ref
            .read(setupActionProvider.notifier)
            ._applyProfileForDisplayOutcome(inheritedContext: commitContext);
        if (displayOutcome == SetupConfigOutcome.superseded) return;
        if (!targetIsCurrent()) return;
        groups = await loadGroups();
        if (!targetIsCurrent()) return;
      }

      if (!_isSnapshotWritableGroups(groups)) {
        final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
        final oldGroups = ref.read(groupsProvider);

        if (ownerProfileId == profileId && oldGroups.isNotEmpty) {
          commonPrint.log(
            'updateGroups groups empty, preserve same-profile old groups: '
            'profileId=$profileId, oldGroups=${oldGroups.length}',
            logLevel: LogLevel.warning,
          );
          ref.read(proxyGroupsSnapshotProvider.notifier).failed('groups empty');
          return;
        }

        final hydrated = await hydrateProxyGroupsSnapshot(
          profileId: profileId,
          allowStaleOnFingerprintMismatch: true,
        );
        if (!targetIsCurrent()) return;

        if (hydrated) {
          commonPrint.log(
            'updateGroups groups empty, fallback to stale snapshot: '
            'profileId=$profileId',
            logLevel: LogLevel.warning,
          );
          ref.read(proxyGroupsSnapshotProvider.notifier).failed('groups empty');
          return;
        }

        commonPrint.log(
          'updateGroups groups empty, no old groups or snapshot fallback: '
          'profileId=$profileId, ownerProfileId=$ownerProfileId, '
          'oldGroups=${oldGroups.length}',
          logLevel: LogLevel.error,
        );

        ref.read(proxyGroupsSnapshotProvider.notifier).failed('groups empty');
        return;
      }

      // profileId guard: user may have switched profile during async refresh
      if (!targetIsCurrent()) {
        StartupTrace.mark(
          'proxy_groups_owner_guard',
          extras: {
            'requested': profileId,
            'current': ref.read(currentProfileProvider)?.id,
          },
        );
        return;
      }

      // Equality check: skip UI rebuild + snapshot save if groups unchanged
      final oldGroups = ref.read(groupsProvider);
      if (_groupsEqual(oldGroups, groups)) {
        ref.read(lastGroupsRefreshAtProvider.notifier).update();
        ref.read(groupsOwnerProfileIdProvider.notifier).set(profileId);
        ref.read(proxyGroupsSnapshotProvider.notifier).fresh();
        await _pruneStaleSelections(identity, groups);
        if (!targetIsCurrent()) return;
        _syncComputedSelectedMap(groups);
        ProxyTrace.noteGroupsConsistent(groups);
        return;
      }

      ref.read(groupsProvider.notifier).value = groups;
      ref.read(groupsOwnerProfileIdProvider.notifier).set(profileId);
      ref.read(proxyGroupsSnapshotProvider.notifier).fresh();
      ref.read(lastGroupsRefreshAtProvider.notifier).update();

      await _pruneStaleSelections(identity, groups);
      if (!targetIsCurrent()) return;

      // A degraded document must not replace the complete profile's cache.
      final latestTarget = _findProfileById(profileId) ?? targetProfile;
      if (ref.read(runtimeSelectionsProvider) == null) {
        await _putProxyGroupsSnapshot(profile: latestTarget, groups: groups);
      }

      if (!targetIsCurrent()) return;
      _syncComputedSelectedMap(groups);
      ProxyTrace.noteGroupsConsistent(groups);
    } catch (e) {
      if (!targetIsCurrent()) return;
      commonPrint.log(
        'update-groups:error profileId=$profileId '
        'elapsedMs=${watch.elapsedMilliseconds} error=$e',
        logLevel: LogLevel.error,
      );

      final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
      final oldGroups = ref.read(groupsProvider);
      final hasSameProfileOldGroups =
          ownerProfileId == profileId && oldGroups.isNotEmpty;

      if (hasSameProfileOldGroups) {
        ref.read(proxyGroupsSnapshotProvider.notifier).failed(e);
        return;
      }

      final hydrated = await hydrateProxyGroupsSnapshot(
        profileId: profileId,
        allowStaleOnFingerprintMismatch: true,
      );
      if (!targetIsCurrent()) return;

      if (hydrated) {
        commonPrint.log(
          'updateGroups error fallback to stale snapshot: profileId=$profileId, error=$e',
          logLevel: LogLevel.warning,
        );
        ref.read(proxyGroupsSnapshotProvider.notifier).failed(e);
        return;
      }

      commonPrint.log(
        'updateGroups failed without fallback: profileId=$profileId, '
        'ownerProfileId=$ownerProfileId, oldGroups=${oldGroups.length}, error=$e',
        logLevel: LogLevel.error,
      );

      ref.read(proxyGroupsSnapshotProvider.notifier).failed(e);
    } finally {
      final ownerProfileId = ref.read(groupsOwnerProfileIdProvider);
      final groupCount = ownerProfileId == profileId
          ? ref.read(groupsProvider).length
          : 0;
      commonPrint.log(
        'update-groups:completed profileId=$profileId '
        'elapsedMs=${watch.elapsedMilliseconds} groupCount=$groupCount '
        'currentProfileId=${ref.read(currentProfileIdProvider)}',
      );
    }
  }

  final _prefetchingProfileIds = <int>{};

  Future<void> prefetchSnapshotForProfile(Profile profile) async {
    if (!_prefetchingProfileIds.add(profile.id)) return;
    try {
      final fingerprint = await _computeProfileFingerprint(profile);
      if (fingerprint == null) return;

      final sortType = ref.read(
        proxiesStyleSettingProvider.select((state) => state.sortType),
      );
      final delayMap = ref.read(delayDataSourceProvider);
      final testUrl = ref.read(
        appSettingProvider.select((state) => state.testUrl),
      );

      final profilePath = await appPath.getProfilePath(profile.id.toString());

      final groups = await coreController.materializeProfileSnapshotGroups(
        profilePath: profilePath,
        selectedMap: profile.selectedMap,
        sortType: sortType,
        delayMap: delayMap,
        defaultTestUrl: testUrl,
      );

      if (!_isSnapshotWritableGroups(groups)) return;

      final latestProfile = _findProfileById(profile.id);
      if (latestProfile == null) return;

      final latestFingerprint = await _computeProfileFingerprint(latestProfile);
      if (fingerprint != latestFingerprint) {
        commonPrint.log(
          'prefetchSnapshotForProfile skipped: fingerprint changed '
          'profileId=${profile.id}',
        );
        return;
      }

      final persisted = await _putProxyGroupsSnapshot(
        profile: latestProfile,
        groups: groups,
      );
      if (!persisted) return;

      commonPrint.log(
        'prefetchSnapshotForProfile success: '
        'profileId=${profile.id}, groups=${groups.length}',
      );
    } catch (e) {
      commonPrint.log('prefetchSnapshotForProfile failed: $e');
    } finally {
      _prefetchingProfileIds.remove(profile.id);
    }
  }

  DateTime? _lastPreheatGroupsRefreshAt;

  void schedulePostActivationPreheat(RuntimeProfileIdentity identity) {
    if (!isRuntimeIdentityActive(identity) ||
        _runningPreheats.containsKey(identity)) {
      return;
    }
    final future = Future<void>(() => _preheatComputedGroups(identity));
    _runningPreheats[identity] = future;
    future.whenComplete(() {
      if (identical(_runningPreheats[identity], future)) {
        _runningPreheats.remove(identity);
      }
    });
  }

  Future<void> _preheatComputedGroups(
    RuntimeProfileIdentity identity,
  ) async {
    if (!isRuntimeIdentityActive(identity)) return;
    StartupTrace.mark(
      'proxy_preheat_started',
      extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
    );
    final groups = ref.read(groupsProvider);
    if (groups.isEmpty) {
      StartupTrace.mark(
        'proxy_preheat_finished',
        extras: {
          'profileId': identity.profileId,
          'epoch': identity.epoch,
          'empty': true,
        },
      );
      return;
    }
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    try {
      await warmUpComputedGroupDelays(
        groups: groups,
        defaultTestUrl: testUrl,
        delayLoader: coreController.getDelay,
        onDelay: (delay) => setDelayForRuntimeIdentity(identity, delay),
        shouldContinue: () => isRuntimeIdentityActive(identity),
      );
      if (!isRuntimeIdentityActive(identity)) {
        StartupTrace.mark(
          'proxy_preheat_cancelled',
          extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
        );
        return;
      }
      StartupTrace.mark(
        'proxy_preheat_finished',
        extras: {'profileId': identity.profileId, 'epoch': identity.epoch},
      );
      // Throttle: skip if last refresh was < 5s ago
      final now = DateTime.now();
      if (_lastPreheatGroupsRefreshAt != null &&
          now.difference(_lastPreheatGroupsRefreshAt!) <
              const Duration(seconds: 5)) {
        return;
      }
      _lastPreheatGroupsRefreshAt = now;
      updateGroupsDebounce(expectedProfileId: identity.profileId);
    } catch (e) {
      commonPrint.log('preheatComputedGroups error: $e');
    }
  }

  void updateCurrentGroupName(String groupName) {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.currentGroupName == groupName) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(currentGroupName: groupName));
  }

  void updateCurrentUnfoldSet(Set<String> value) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(unfoldSet: value));
  }

  void setDelay(Delay delay) {
    ref.read(delayDataSourceProvider.notifier).setDelay(delay);
  }

  bool setDelayForRuntimeIdentity(
    RuntimeProfileIdentity identity,
    Delay delay,
  ) {
    if (!isRuntimeIdentityActive(identity)) return false;
    setDelay(delay);
    return true;
  }

  final _providerReads = ProviderCardReads();

  // A settings reload can replace all providers without changing profile ID.
  // Never retry a rejected write against a freshly fetched card.
  Future<bool> _reloadProviderCards(RuntimeProfileIdentity identity) async {
    if (!isRuntimeIdentityActive(identity)) return false;
    final request = _providerReads.begin();
    try {
      return await fetchAndPublishRuntimeProjection(
        targetProfileId: identity.profileId,
        currentProfileId: () =>
            request == _providerReads.latest && isRuntimeIdentityActive(identity)
            ? identity.profileId
            : null,
        fetch: () => coreController.getExternalProviders(requireResponse: true),
        publish: (cards) {
          ref.read(providersProvider.notifier).value = cards;
        },
      );
    } catch (_) {
      // A failed projection must not roll back a confirmed configuration.
      commonPrint.log('Provider list unavailable', logLevel: LogLevel.warning);
      return false;
    }
  }

  Future<ExternalProvider?> refreshExternalProviderProjection(
    RuntimeProfileIdentity identity,
    String providerName,
  ) {
    final cardRead = _providerReads.latest;
    return _providerProjection.refresh(
      identity: identity,
      providerName: providerName,
      isActive: (target) =>
          cardRead == _providerReads.latest && isRuntimeIdentityActive(target),
      fetch: () => coreController.getExternalProvider(providerName),
      publish: (provider) {
        if (provider == null ||
            !ref.read(providersProvider).any(
              (p) =>
                  p.name == provider.name &&
                  p.type == provider.type &&
                  p.generation == provider.generation,
            )) {
          return;
        }
        ref.read(providersProvider.notifier).setProvider(provider);
      },
    );
  }

  final _providerBatch = ProviderRefreshBatch();

  Future<List<UpdatingMessage>?> refreshAllProviders(RuntimeProfileIdentity identity) {
    final cards = ref.read(providersProvider);
    final generation = cards.firstOrNull?.generation;
    return _providerBatch.run(
      providers: cards,
      current: () => ref.mounted && isRuntimeIdentityActive(identity) &&
          ref.read(providersProvider).firstOrNull?.generation == generation,
      refresh: (provider) => updateProvider(
        provider,
        identity: identity,
        showLoading: true,
      ),
      unconfirmed: CoreCommandOutcome.unconfirmed,
    );
  }

  Future<String?> updateProvider(
    ExternalProvider provider, {
    RuntimeProfileIdentity? identity,
    bool showLoading = false,
  }) async {
    final targetIdentity = identity ?? captureRuntimeProfileIdentity();
    if (targetIdentity == null || !isRuntimeIdentityActive(targetIdentity)) {
      return null;
    }
    final loadingKey = provider.updatingKey;
    final token = provider.generation?.isNotEmpty == true ? _sourceToken(provider) : null;
    final operation = BetaDiagnostics.begin(
      DiagnosticOperation.providerRefresh,
      contextKey: token == null ? null : (targetIdentity.epoch, token),
    );
    final watch = Stopwatch()..start();
    DiagnosticEvent? result = DiagnosticEvent.providerRefreshUnknown;
    try {
      if (showLoading) {
        _runtimeLoadingProviderKeys.add(loadingKey);
        ref.read(isUpdatingProvider(loadingKey).notifier).value = true;
      }
      final update = await runRuntimeMutationIfCurrent(
        identity: targetIdentity,
        isCurrent: isRuntimeIdentityActive,
        mutation: () => coreController.updateExternalProvider(provider),
      );
      if (!update.current) {
        result = null;
        return null;
      }
      final message = update.value!;
      result = providerWriteOutcome(
        message,
        importing: false,
        stale: CoreController.staleProviderMessage,
      );
      if (message == CoreController.staleProviderMessage) {
        await _reloadProviderCards(targetIdentity);
      }
      if (message.isNotEmpty) return message;
      await refreshExternalProviderProjection(targetIdentity, provider.name);
      if (!isRuntimeIdentityActive(targetIdentity)) return null;
      return '';
    } finally {
      if (result == null) {
        operation.cancel();
      } else {
        if (result == DiagnosticEvent.providerRefreshFailed) {
          if (provider.type == 'Rule') operation.record(DiagnosticEvent.providerRuleFailed);
          if (provider.type == 'Proxy') operation.record(DiagnosticEvent.providerProxyFailed);
        }
        operation.finish(result, durationMs: watch.elapsedMilliseconds);
      }
      if (showLoading && isRuntimeIdentityActive(targetIdentity)) {
        _runtimeLoadingProviderKeys.remove(loadingKey);
        ref.read(isUpdatingProvider(loadingKey).notifier).value = false;
      }
    }
  }

  Future<String?> sideLoadProvider({
    required RuntimeProfileIdentity identity,
    required ExternalProvider provider,
    required List<int> bytes,
  }) async {
    if (!isRuntimeIdentityActive(identity)) return null;
    final operation = BetaDiagnostics.begin(DiagnosticOperation.providerImport);
    final watch = Stopwatch()..start();
    DiagnosticEvent? result = DiagnosticEvent.providerImportUnknown;
    try {
      final receipt = await importProviderText(
        path: provider.path,
        bytes: bytes,
        isCurrent: () => isRuntimeIdentityActive(identity),
        submit: (data) async {
          final message = await coreController.sideLoadExternalProvider(
            provider: provider,
            data: data,
          );
          if (message == CoreController.staleProviderMessage) {
            await _reloadProviderCards(identity);
          }
          return message;
        },
        refresh: () => refreshExternalProviderProjection(identity, provider.name),
      );
      result = providerWriteOutcome(
        receipt,
        importing: true,
        stale: CoreController.staleProviderMessage,
      );
      return receipt;
    } finally {
      if (result == null) {
        operation.cancel();
      } else {
        operation.finish(result, durationMs: watch.elapsedMilliseconds);
      }
    }
  }
}
