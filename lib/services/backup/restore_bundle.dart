import 'dart:typed_data';

import 'package:fl_clash/models/models.dart';

enum BackupSourceFormat {
  workerUnifiedV1,
  clashVergeRev,
  slclashProfilesV2,
  slclashProfilesV1,
  slclashDatabase,
  slclashLegacyV201,
}

enum ProviderCachePolicy { preserve, invalidateRestoredProfiles }

enum RestoreScope { all, profilesOnly }

class StagedRestoreFile {
  final String relativePath;
  final Uint8List bytes;

  StagedRestoreFile({required this.relativePath, required this.bytes});
}

/// Format-neutral, fully parsed input to the restore commit pipeline.
///
/// Parsers own format conversion. This model intentionally contains current
/// application models only, so no archive/version branching reaches the
/// database or filesystem commit code.
class RestoreBundle {
  final BackupSourceFormat sourceFormat;
  final List<Profile> profiles;
  // Only populated when local rows were used to remap incoming identities.
  final List<Profile>? matchedAgainst;
  // Recheck file-backed identity and policy collisions under the commit lock.
  final Future<void> Function()? verifyLocalAssociations;
  final List<Script> scripts;
  final List<Rule> rules;
  final List<ProfileRuleLink> links;
  final List<ProxyGroup> proxyGroups;
  final Config? config;
  final int? currentProfileId;
  final List<StagedRestoreFile> files;
  final ProviderCachePolicy providerCachePolicy;
  final RestoreScope scope;

  /// Original, fully validated Worker v1 archive retained in normal backups.
  ///
  /// Worker v1 carries immutable identity metadata that cannot be reconstructed
  /// from the Slclash profile database. Keeping the validated bytes prevents
  /// Slclash from guessing or impersonating a Worker-produced archive.
  final Uint8List? workerUnifiedArchive;
  final bool replaceWorkerUnifiedArchive;

  const RestoreBundle({
    required this.sourceFormat,
    required this.profiles,
    this.matchedAgainst,
    this.verifyLocalAssociations,
    this.scripts = const [],
    this.rules = const [],
    this.links = const [],
    this.proxyGroups = const [],
    this.config,
    this.currentProfileId,
    this.files = const [],
    this.providerCachePolicy = ProviderCachePolicy.preserve,
    this.scope = RestoreScope.all,
    this.workerUnifiedArchive,
    this.replaceWorkerUnifiedArchive = false,
  });
}

class RestoreValidationException implements Exception {
  final String message;

  const RestoreValidationException(this.message);

  @override
  String toString() => 'RestoreValidationException: $message';
}

class RestoreCommitResult {
  final int? currentProfileId;
  final Set<int> restoredProfileIds;
  final Config? config;

  const RestoreCommitResult({
    required this.currentProfileId,
    required this.restoredProfileIds,
    this.config,
  });
}
