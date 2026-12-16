/// The configuration token is the last acknowledged runtime record itself.
/// A same-profile reload publishes a new record even when the ID is unchanged.
typedef HealthObservationSnapshot = ({
  int profileId,
  int? selectedProfileId,
  int selectionRevision,
  int activeProfileId,
  int? configuredProfileId,
  Object configuration,
  int connectionEpoch,
  int lifecycle,
  String sourceUrl,
  DateTime? updatedAt,
});

/// A null snapshot denotes unavailable or no longer active runtime identity.
/// An absent/deleted preference falls back to the current profile. A valid
/// preference for another profile must never relabel the current leaf list.
bool Function()? captureHealthObservationGuard(
  HealthObservationSnapshot? Function() read,
) {
  final initial = read();
  if (initial == null ||
      initial.profileId != initial.activeProfileId ||
      initial.profileId != initial.configuredProfileId ||
      (initial.selectedProfileId != null &&
          initial.selectedProfileId != initial.profileId)) {
    return null;
  }
  return () => read() == initial;
}
