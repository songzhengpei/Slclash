part of '../action.dart';

class _ProfileTrace {
  _ProfileTrace(this.origin, {Profile? source})
      : _operation = BetaDiagnostics.begin(
          DiagnosticOperation.profile,
          contextKey: source == null ? null : _sourceToken(source),
        );

  final DiagnosticTicket _operation;
  final DiagnosticEvent origin;
  final _watch = Stopwatch()..start();
  DiagnosticEvent failure = DiagnosticEvent.profileDownloadFailed;

  Future<String> Function(String) validate(Future<String> Function(String) check) {
    return (path) async {
      failure = DiagnosticEvent.profileValidationFailed;
      final message = await check(path);
      if (message.isEmpty) failure = DiagnosticEvent.profileWriteFailed;
      return message;
    };
  }

  void finish(DiagnosticEvent result) {
    _operation.record(origin);
    if (result == DiagnosticEvent.profileFailed) _operation.record(failure);
    _operation.finish(result, durationMs: _watch.elapsedMilliseconds);
  }
}

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  // Preparing the core is independent of starting/resuming the VPN.
  Future<T> _withSourceCore<T>(Future<T> Function() operation) =>
      runProfileSourceWithReadyCore(
        ensureReady: ref.read(coreActionProvider.notifier).ensureCoreReady,
        operation: operation,
      );

  Future<String> _validateSource(String path) =>
      _withSourceCore(() => coreController.validateConfig(path));
  final Map<String, Set<ProfileSourceMutationToken>> _activeLoadingUpdates = {};

  void _beginLoading(String updatingKey, ProfileSourceMutationToken token) {
    final active = _activeLoadingUpdates.putIfAbsent(updatingKey, () => {});
    active.add(token);
    if (ref.mounted) {
      ref.read(isUpdatingProvider(updatingKey).notifier).value = true;
    }
  }

  void _endLoading(String updatingKey, ProfileSourceMutationToken token) {
    final active = _activeLoadingUpdates[updatingKey];
    if (active == null || !active.remove(token)) return;
    if (active.isEmpty) {
      _activeLoadingUpdates.remove(updatingKey);
      if (ref.mounted) {
        ref.read(isUpdatingProvider(updatingKey).notifier).value = false;
      }
    }
  }

  @override
  void build() {
    ref.onDispose(_activeLoadingUpdates.clear);
  }

  void updateSelectedMapEntryForProfile(
    int profileId,
    String groupName,
    String proxyName,
  ) {
    if (ref.read(currentProfileIdProvider) == profileId) {
      ref.read(selectionPreviewProvider.notifier).show(groupName, proxyName);
    }
  }

  void updateCurrentComputedSelectedMap(
    Map<String, String> computedSelectedMap,
  ) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    final next = Map<String, String>.from(computedSelectedMap);
    final current = currentProfile.computedSelectedMap;
    final sameLength = current.length == next.length;
    final sameContent =
        sameLength && current.entries.every((e) => next[e.key] == e.value);
    if (sameContent) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(computedSelectedMap: next));
  }

  Future<void> deleteProfile(int id) async {
    await profileSourceMutationOwner.invalidateAndCommit(id, () async {
      await runAuthoritativeProfileDelete(
        commitDatabaseDelete: () async {
          await deleteProfileAndOwner(database, await appPath.homeDirPath, id);
        },
        applyCommittedProjection: () {
          ref.read(profilesProvider.notifier).applyCommittedDelete(id);
        },
        updateDesiredProfile: () async {
          await convergeDesiredProfileAfterDelete(
            deletedProfileId: id,
            currentProfileId: ref.read(currentProfileIdProvider),
            remainingProfiles: ref.read(profilesProvider),
            setCurrentProfileId: (profileId) {
              ref
                  .read(proxiesActionProvider.notifier)
                  .beginRuntimeProfileTransition(profileId);
              ref.read(currentProfileIdProvider.notifier).value = profileId;
            },
            stopLastProfile: () =>
                ref.read(setupActionProvider.notifier).updateStatus(false),
          );
        },
        cleanupResources: () async {
          _pruneProfileOverrides(id);
          await clearEffect(id);
        },
      );
    });
  }

  Future<void> autoUpdateProfiles() async {
    await runAutoProfileRefreshLoop(
      capturedProfiles: ref.read(profilesProvider),
      refresh: (profile) async {
        await updateProfile(profile, publishInput: false, automatic: true);
      },
      onError: (error) {
        commonPrint.log(error.toString(), logLevel: LogLevel.warning);
      },
    );
  }

  void putProfile(Profile profile) {
    final existing = ref.read(profilesProvider).getProfile(profile.id);
    final updated = applyProfileForm(existing, profile);
    if (updated == null) return;
    ref.read(profilesProvider.notifier).put(updated);
    _selectFirst(updated);
  }

  void _selectFirst(Profile profile) {
    if (ref.read(currentProfileIdProvider) != null) return;
    ref
        .read(proxiesActionProvider.notifier)
        .beginRuntimeProfileTransition(profile.id);
    ref.read(currentProfileIdProvider.notifier).value = profile.id;
  }

  void _pruneProfileOverrides(int profileId) {
    final current = ref.read(configOverridesProvider);
    final next = current.pruneProfileOwners(profileId);
    if (!identical(current, next)) {
      ref.read(configOverridesProvider.notifier).value = next;
    }
  }

  void _publishSource(Profile original, Profile committed) {
    if (original.url != committed.url) {
      // Source URL changes rotate the owner token; drop orphaned overrides.
      _pruneProfileOverrides(committed.id);
      if (ref.read(currentProfileIdProvider) == committed.id) {
        // Invalidate outstanding selections and computed-group reads before
        // publishing a different source under the same numeric profile ID.
        ref.read(proxiesActionProvider.notifier)
            ._advanceRuntimeProfile(committed.id, sourceChanged: true);
      }
    }
    ref.read(profilesProvider.notifier).applyCommittedSource(committed);
  }

  Future<void> updateProfiles() async {
    for (final profile in List<Profile>.of(ref.read(profilesProvider))) {
      if (profile.type == ProfileType.file) continue;
      try {
        await updateProfile(profile, publishInput: false);
      } catch (e, s) {
        commonPrint.log(
          'updateProfiles failed for ${profile.label}: $e\n$s',
          logLevel: LogLevel.warning,
        );
      }
    }
  }

  Future<ProfileSourceMutationOutcome> updateProfile(
    Profile profile, {
    bool showLoading = false,
    required bool publishInput,
    bool applyAfterCommit = true,
    bool automatic = false,
  }) async {
    final token = profileSourceMutationOwner.begin(profile.id);
    final original = ref.read(profilesProvider).getProfile(profile.id);
    if (original == null || (!publishInput && original.url != profile.url)) {
      return ProfileSourceMutationOutcome.superseded;
    }
    final trace = _ProfileTrace(
      publishInput ? DiagnosticEvent.profileEdit :
          automatic ? DiagnosticEvent.profileAutomatic : DiagnosticEvent.profileManual,
      source: publishInput ? null : original,
    );
    final scope = BetaDiagnostics.scope();
    var event = DiagnosticEvent.profileCancelled;
    try {
      if (showLoading) {
        _beginLoading(profile.updatingKey, token);
      }
      late final ProfileSourceResponse response;
      try {
        response = await profile.downloadSource();
      } catch (_) {
        if (!profileSourceMutationOwner.isCurrent(token)) {
          return ProfileSourceMutationOutcome.superseded;
        }
        rethrow;
      }
      trace.failure = DiagnosticEvent.profileWriteFailed;
      final profilePath = await appPath.getProfilePath(profile.id.toString());
      late final StagedProfileFile staged;
      try {
        staged = await stageProfileFile(
          targetPath: profilePath,
          bytes: response.bytes,
          validate: trace.validate(_validateSource),
        );
      } catch (_) {
        if (!profileSourceMutationOwner.isCurrent(token)) {
          return ProfileSourceMutationOutcome.superseded;
        }
        rethrow;
      }
      Profile? committedProfile;
      var outcome = ProfileSourceMutationOutcome.superseded;
      try {
        outcome = await profileSourceMutationOwner.commit(token, () async {
          final latest = ref.read(profilesProvider).getProfile(profile.id);
          if (!isProfileSourceIdentityCurrent(
            latest,
            profileId: profile.id,
            sourceUrl: original.url,
          )) {
            throw const ProfileSourceMutationSuperseded();
          }
          committedProfile = await commitProfileSource(
            db: database,
            target: File(profilePath),
            staged: staged,
            bytes: response.bytes,
            input: profile,
            original: original,
            edit: publishInput,
            response: response,
          );
          _publishSource(original, committedProfile!);
        });
      } on ProfileSourceMutationSuperseded {
        outcome = ProfileSourceMutationOutcome.superseded;
      } finally {
        await staged.dispose();
      }
      if (outcome == ProfileSourceMutationOutcome.committed) {
        event = DiagnosticEvent.profileUpdated;
      }
      final newProfile = committedProfile;
      if (outcome == ProfileSourceMutationOutcome.superseded ||
          newProfile == null ||
          !applyAfterCommit) {
        return outcome;
      }
      // Only the current profile needs a full ApplyConfig. Unused subscriptions
      // stay as YAML until the user switches; prefetching them here kept a
      // second parsed tree alive in :remote after every sync.
      if (newProfile.id == ref.read(currentProfileIdProvider)) {
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(
              silence: true,
              onSourceApplied: (source, result) {
                // Superseded, skipped and non-current subscriptions do not
                // prove that this download was applied.
                if (!identical(source, newProfile)) return;
                scope.record(result == DiagnosticEvent.configApplied
                    ? DiagnosticEvent.profileApplied
                    : DiagnosticEvent.profileApplyFailed);
              },
            );
      }
      return outcome;
    } catch (_) {
      event = profileSourceMutationOwner.isCurrent(token)
          ? DiagnosticEvent.profileFailed
          : DiagnosticEvent.profileCancelled;
      rethrow;
    } finally {
      trace.finish(event);
      if (showLoading) {
        _endLoading(profile.updatingKey, token);
      }
    }
  }

  Future<ProfileSourceMutationOutcome> replaceProfileSource(
    Profile profile,
    Uint8List bytes,
  ) async {
    final token = profileSourceMutationOwner.begin(profile.id);
    final original = ref.read(profilesProvider).getProfile(profile.id);
    if (original == null) return ProfileSourceMutationOutcome.superseded;
    final trace = _ProfileTrace(DiagnosticEvent.profileEdit);
    trace.failure = DiagnosticEvent.profileWriteFailed;
    var result = DiagnosticEvent.profileFailed;
    try {
      final outcome = await _replaceSource(profile, bytes, token, original, trace);
      result = outcome == ProfileSourceMutationOutcome.committed
          ? DiagnosticEvent.profileUpdated : DiagnosticEvent.profileCancelled;
      return outcome;
    } finally {
      trace.finish(result);
    }
  }

  Future<ProfileSourceMutationOutcome> _replaceSource(
    Profile profile, Uint8List bytes, ProfileSourceMutationToken token,
    Profile original, _ProfileTrace trace,
  ) async {
    final profilePath = await appPath.getProfilePath(profile.id.toString());
    late final StagedProfileFile staged;
    try {
      staged = await stageProfileFile(
        targetPath: profilePath,
        bytes: bytes,
        validate: trace.validate(_validateSource),
      );
    } catch (_) {
      if (!profileSourceMutationOwner.isCurrent(token)) {
        return ProfileSourceMutationOutcome.superseded;
      }
      rethrow;
    }
    try {
      return await profileSourceMutationOwner.commit(token, () async {
        final latest = ref.read(profilesProvider).getProfile(profile.id);
        if (latest == null || latest.url != original.url) {
          throw const ProfileSourceMutationSuperseded();
        }
        final committed = await commitProfileSource(
          db: database,
          target: File(profilePath),
          staged: staged,
          bytes: bytes,
          input: profile,
          original: original,
          edit: true,
        );
        _publishSource(original, committed);
      });
    } on ProfileSourceMutationSuperseded {
      return ProfileSourceMutationOutcome.superseded;
    } finally {
      await staged.dispose();
    }
  }

  Future<Profile> _addSource(Profile profile, {Uint8List? fileData}) async {
    final token = profileSourceMutationOwner.begin(profile.id);
    final trace = _ProfileTrace(fileData == null
        ? DiagnosticEvent.profileUrlImport : DiagnosticEvent.profileFileImport);
    var result = DiagnosticEvent.profileFailed;
    try {
      final added = await _commitAdded(profile, token, trace, fileData);
      result = DiagnosticEvent.profileUpdated;
      return added;
    } on ProfileSourceMutationSuperseded {
      result = DiagnosticEvent.profileCancelled;
      rethrow;
    } finally {
      trace.finish(result);
    }
  }

  Future<Profile> _commitAdded(
    Profile profile, ProfileSourceMutationToken token, _ProfileTrace trace,
    Uint8List? fileData,
  ) async {
    final response = fileData == null ? await profile.downloadSource() : null;
    trace.failure = DiagnosticEvent.profileWriteFailed;
    final bytes = fileData ?? response!.bytes;
    final path = await appPath.getProfilePath(profile.id.toString());
    final staged = await stageProfileFile(
      targetPath: path,
      bytes: bytes,
      validate: trace.validate(_validateSource),
    );
    try {
      late final Profile added;
      final outcome = await profileSourceMutationOwner.commit(token, () async {
        added = await commitProfileSource(
          db: database,
          target: File(path),
          staged: staged,
          bytes: bytes,
          input: profile,
          original: null,
          edit: true,
          response: response,
        );
        ref.read(profilesProvider.notifier).applyCommittedSource(added);
      });
      if (outcome != ProfileSourceMutationOutcome.committed) {
        throw const ProfileSourceMutationSuperseded();
      }
      return added;
    } finally {
      await staged.dispose();
    }
  }

  Future<void> addProfileFormFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    final bytes = platformFile?.bytes;
    if (bytes == null) return;
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(currentPageLabelProvider.notifier).toProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async {
        return _addSource(
          Profile.normal(label: platformFile?.name),
          fileData: bytes,
        );
      },
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      _selectFirst(profile);
    }
  }

  Future<void> addProfileFormURL(
    String url, {
    String? label,
    bool autoUpdate = true,
    Duration autoUpdateDuration = defaultUpdateDuration,
  }) async {
    if (globalState.navigatorKey.currentState?.canPop() ?? false) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    ref.read(currentPageLabelProvider.notifier).value = PageLabel.profiles;
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async {
        final normalizedLabel = label?.trim();
        final profile =
            Profile.normal(
              url: url,
              label: normalizedLabel?.isNotEmpty == true
                  ? normalizedLabel
                  : null,
            ).copyWith(
              autoUpdate: autoUpdate,
              autoUpdateDuration: autoUpdateDuration,
            );
        return _addSource(profile);
      },
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      _selectFirst(profile);
    }
  }

  void setProfileAndAutoApply(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    if (profile.id == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  void reorder(List<Profile> profiles) {
    ref.read(profilesProvider.notifier).reorder(profiles);
  }

  Future<void> clearEffect(int profileId) async {
    // The source transaction has already retired the YAML and its owner.
    final providersDirPath = await appPath.getProvidersDirPath(
      profileId.toString(),
    );
    final message = await coreController.deleteFile(providersDirPath);
    if (message.isNotEmpty) {
      throw ProfileResourceCleanupException(message);
    }
  }
}
