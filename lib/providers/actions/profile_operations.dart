part of '../action.dart';

@visibleForTesting
Future<void> runAutoProfileRefreshLoop({
  required Iterable<Profile> capturedProfiles,
  required Future<void> Function(Profile profile) refresh,
  required void Function(Object error) onError,
}) async {
  for (final profile in capturedProfiles) {
    if (!profile.autoUpdate) continue;
    final isNotNeedUpdate = profile.lastUpdateDate
        ?.add(profile.autoUpdateDuration)
        .isBeforeNow;
    if (isNotNeedUpdate == false || profile.type == ProfileType.file) {
      continue;
    }
    try {
      await refresh(profile);
    } catch (error) {
      onError(error);
    }
  }
}

@visibleForTesting
Future<void> runAuthoritativeProfileDelete({
  required Future<void> Function() commitDatabaseDelete,
  required void Function() applyCommittedProjection,
  required FutureOr<void> Function() updateDesiredProfile,
  required Future<void> Function() cleanupResources,
}) async {
  await commitDatabaseDelete();
  applyCommittedProjection();
  await updateDesiredProfile();
  await cleanupResources();
}

@visibleForTesting
Future<void> convergeDesiredProfileAfterDelete({
  required int deletedProfileId,
  required int? currentProfileId,
  required List<Profile> remainingProfiles,
  required void Function(int? profileId) setCurrentProfileId,
  required Future<void> Function() stopLastProfile,
}) async {
  if (currentProfileId != deletedProfileId) return;
  if (remainingProfiles.isNotEmpty) {
    setCurrentProfileId(remainingProfiles.first.id);
    return;
  }
  setCurrentProfileId(null);
  await stopLastProfile();
}

final class ProfileResourceCleanupException implements Exception {
  const ProfileResourceCleanupException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class RuntimeConfigPostUpdateContext {
  const RuntimeConfigPostUpdateContext({
    required this.lease,
    required this.targetProfile,
  });

  final RuntimeConfigCommitLease lease;
  final Profile? targetProfile;

  int? get targetProfileId => targetProfile?.id;
}

// Settings can replace providers without changing the active profile. Check
// the same read again after loading groups, before publishing either result.
@visibleForTesting
final class ProviderCardReads {
  int _latest = 0;

  int get latest => _latest;
  int begin() => ++_latest;

  void requireLatest(int request) {
    if (request != _latest) throw StateError('Provider read superseded');
  }
}

@visibleForTesting
Future<bool> fetchAndPublishRuntimeProjection<T>({
  required int targetProfileId,
  required int? Function() currentProfileId,
  required Future<T> Function() fetch,
  required void Function(T value) publish,
}) async {
  if (currentProfileId() != targetProfileId) return false;
  final value = await fetch();
  if (currentProfileId() != targetProfileId) return false;
  publish(value);
  return true;
}

@visibleForTesting
Future<bool> warmUpRuntimeDelaysForProfile({
  required int targetProfileId,
  required int? Function() currentProfileId,
  required Future<void> Function(void Function(Delay delay) onDelay) warmUp,
  required void Function(Delay delay) publish,
}) async {
  if (currentProfileId() != targetProfileId) return false;
  await warmUp((delay) {
    if (currentProfileId() == targetProfileId) {
      publish(delay);
    }
  });
  return currentProfileId() == targetProfileId;
}

@visibleForTesting
void scheduleRuntimeProjectionRefresh({
  required Debouncer scheduler,
  required Object tag,
  required int? expectedProfileId,
  required int? Function() currentProfileId,
  required void Function() refresh,
  Duration? duration,
}) {
  scheduler.call(tag, () {
    if (expectedProfileId != null && currentProfileId() != expectedProfileId) {
      return;
    }
    refresh();
  }, duration: duration);
}
