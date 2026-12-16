import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/restore_bundle.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:path/path.dart' as p;

import 'backup_config.dart';

part 'restore_journal.dart';

typedef ProfileYamlValidator =
    Future<void> Function(int profileId, Uint8List bytes);
typedef RestoreConfigReader = Future<Config?> Function();
typedef RestoreConfigWriter = Future<bool> Function(Config config);
// Null denotes an ownership conflict, false a failed persistence attempt.
typedef RestoreConfigCompareAndSet =
    Future<bool?> Function(Config? expected, Config? next);
typedef RestoreProgressCallback =
    void Function(String stage, int? profileCount);

class RestoreRollbackException extends RestoreValidationException {
  final Object cause;
  final List<String> incomplete;

  RestoreRollbackException(this.cause, this.incomplete)
    : super('incomplete restore rollback: ${incomplete.join(', ')}');
}

class RestorePaths {
  final String profilesDirectory;
  final String scriptsDirectory;
  final String? workerUnifiedArchivePath;

  const RestorePaths({
    required this.profilesDirectory,
    required this.scriptsDirectory,
    this.workerUnifiedArchivePath,
  });

  String get providersDirectory => p.join(profilesDirectory, 'providers');
}

class RestoreService {
  final Database database;
  final RestorePaths paths;
  final ProfileYamlValidator? validateProfileYaml;
  final RestoreConfigReader? readConfig;
  final RestoreConfigWriter? writeConfig;
  final RestoreConfigCompareAndSet? compareAndSetConfig;
  final RestoreProgressCallback? onProgress;
  final Future<void> Function()? prepareRestore;
  final ProfileSourceMutationOwner? sourceMutationOwner;

  const RestoreService({
    required this.database,
    required this.paths,
    this.validateProfileYaml,
    this.readConfig,
    this.writeConfig,
    this.compareAndSetConfig,
    this.onProgress,
    this.prepareRestore,
    this.sourceMutationOwner,
  });

  /// Run before preferences, migrations and core setup during cold startup.
  /// A failed rollback is retried under all source gates, never by a delayed
  /// callback racing newer writes.
  Future<void> recoverPending() async {
    final journal = _RestoreJournal(this);
    if (await _RestoreJournal._type(journal.pending.path) ==
            FileSystemEntityType.notFound &&
        await _RestoreJournal._type(journal.obsolete.path) ==
            FileSystemEntityType.notFound) {
      return;
    }
    await (sourceMutationOwner ?? profileSourceMutationOwner)
        .invalidateAndCommitAll(const [], journal.recover, replaceAll: true);
  }

  Future<RestoreCommitResult> restore(
    RestoreBundle bundle, {
    bool override = true,
  }) async {
    await recoverPending();
    // Preflight is not a rollback snapshot. A new id appearing during
    // validation is not part of the user's overwrite selection.
    final observed =
        bundle.matchedAgainst ?? await database.profilesDao.query().get();
    await _validate(bundle);
    onProgress?.call('validated', bundle.profiles.length);
    final profileIds = bundle.profiles.map((e) => e.id).toSet();
    final selected =
        bundle.currentProfileId != null &&
            profileIds.contains(bundle.currentProfileId)
        ? bundle.currentProfileId
        : (bundle.profiles.isEmpty ? null : bundle.profiles.first.id);
    final observedIds = observed.map((row) => row.id).toSet();
    Config? restoredConfig;
    await (sourceMutationOwner ?? profileSourceMutationOwner)
        .invalidateAndCommitAll(
          {...profileIds, if (override) ...observedIds},
          () async {
            restoredConfig = await _commit(
              bundle,
              profileIds,
              selected,
              override,
              observedIds,
            );
          },
          replaceAll: override,
        );
    onProgress?.call('committed', bundle.profiles.length);
    return RestoreCommitResult(
      currentProfileId: selected,
      restoredProfileIds: profileIds,
      config: bundle.config == null ? null : restoredConfig,
    );
  }

  Future<Config?> _commit(
    RestoreBundle bundle,
    Set<int> profileIds,
    int? selected,
    bool override,
    Set<int> observedIds,
  ) async {
    await requireSettledProfileSources(p.dirname(paths.profilesDirectory));
    final profilesOnly = bundle.scope == RestoreScope.profilesOnly;
    // Even a subscriptions-only restore owns the selected profile id.
    // Persist it before COMMIT, without exporting or resetting local options.
    final selectionOnly = bundle.config == null &&
        readConfig != null && compareAndSetConfig != null;
    final previousConfig = bundle.config == null && !selectionOnly
        ? null
        : await readConfig?.call();
    final restoredConfig = selectionOnly
        ? (previousConfig ?? Config.realFromJson(null))
            .copyWith(currentProfileId: selected)
        : bundle.config == null
            ? null
            : preserveLocalBackupSecrets(
                bundle.config!.copyWith(currentProfileId: selected),
                previousConfig,
              );
    final writer = writeConfig;
    final compareAndSet = compareAndSetConfig;
    final persist = writer != null || compareAndSet != null;
    if (restoredConfig != null &&
        persist &&
        (readConfig == null ||
            (previousConfig == null && compareAndSet == null))) {
      throw const RestoreValidationException('cannot snapshot local settings');
    }
    var configAttempted = false;
    final oldProfiles = await database.profilesDao.query().get();
    final oldScripts = await database.scriptsDao.query().get();
    final journal = _RestoreJournal(this);
    await journal.prepare(
      _targets(bundle, profileIds, oldProfiles, oldScripts, override),
      previousConfig,
      persist ? restoredConfig : null,
    );
    try {
      onProgress?.call('journal-ready', bundle.profiles.length);
      await database.transaction(() async {
        if (!const ListEquality<Profile>().equals(
              oldProfiles, await database.profilesDao.query().get()) ||
            !const ListEquality<Script>().equals(
              oldScripts, await database.scriptsDao.query().get())) {
          throw const RestoreValidationException('local data changed during restore');
        }
        final currentIds = oldProfiles.map((row) => row.id).toSet();
        final affected = {
          ...profileIds,
          if (override) ...currentIds,
          if (override) ...observedIds,
        };
        if (affected.any(
              (id) => currentIds.contains(id) != observedIds.contains(id),
            ) ||
            (bundle.matchedAgainst != null &&
                !const ListEquality<Profile>().equals(
                  bundle.matchedAgainst,
                  oldProfiles,
                ))) {
          throw const RestoreValidationException(
            'profiles changed during restore',
          );
        }
        await bundle.verifyLocalAssociations?.call();
        if (profilesOnly) {
          final scripts = oldScripts.map((row) => row.id).toSet();
          if (bundle.profiles.any(
            (row) => row.scriptId != null && !scripts.contains(row.scriptId),
          )) {
            throw const RestoreValidationException(
              'local script changed during restore',
            );
          }
        }
        if (profilesOnly) {
          await database.restoreProfilesOnly(
            bundle.profiles,
            isOverride: override,
          );
          await database.proxyGroupsSnapshotsDao.deleteSnapshots({
            ...profileIds,
            if (override) ...oldProfiles.map((profile) => profile.id),
          });
        } else {
          await database.restore(
            bundle.profiles,
            bundle.scripts,
            bundle.rules,
            bundle.links,
            bundle.proxyGroups,
            isOverride: override,
          );
        }
        onProgress?.call('database-restored', bundle.profiles.length);
        await journal.install();
        onProgress?.call('files-committed', bundle.profiles.length);
        onProgress?.call('archive-committed', bundle.profiles.length);
        if (restoredConfig != null && persist) {
          // A failed write can still have changed the preferences cache.
          await journal.settings.create(exclusive: true);
          configAttempted = true;
          final applied = compareAndSet != null
              ? await compareAndSet(previousConfig, restoredConfig)
              : await writer!(restoredConfig);
          if (applied == null) {
            configAttempted = false;
            await journal.settings.delete();
            throw const RestoreValidationException(
              'local settings changed during restore',
            );
          }
          if (!applied) {
            throw const RestoreValidationException(
              'failed to persist backup settings',
            );
          }
          onProgress?.call('settings-applied', bundle.profiles.length);
        }
        await journal.recordCommit();
      });
    } catch (failure) {
      // The transaction future includes SQLite COMMIT. Keep the source gates
      // until both compensations have been attempted exactly once.
      // If COMMIT succeeded but the transaction future lost its reply,
      // SQLite wins. An unreadable receipt leaves both versions intact.
      if (await journal.committed()) {
        await journal.finishCommitted();
        return restoredConfig;
      }
      final incomplete = <String>[];
      try {
        await journal.rollbackFiles();
      } catch (_) {
        incomplete.add('files');
      }
      if (configAttempted) {
        try {
          await journal.settings.rename(journal.compensating.path);
          if (!await _undoSettings(restoredConfig, previousConfig)) {
            incomplete.add('settings');
          } else {
            await journal.compensating.delete();
          }
        } catch (_) {
          incomplete.add('settings');
        }
      }
      if (incomplete.isNotEmpty) {
        throw RestoreRollbackException(failure, incomplete);
      }
      await journal.finish();
      rethrow;
    }
    onProgress?.call('sqlite-committed', bundle.profiles.length);
    await journal.finishCommitted();
    return restoredConfig;
  }

  Future<bool> _undoSettings(Config? expected, Config? previous) async {
    final compareAndSet = compareAndSetConfig;
    if (compareAndSet != null) {
      // A later edit owns the value and must survive rollback.
      return await compareAndSet(expected, previous) != false;
    }
    final current = await readConfig!();
    if (current != expected && current != previous) return true;
    return writeConfig!(previous!);
  }

  Map<String, List<int>?> _targets(
    RestoreBundle bundle,
    Set<int> profileIds,
    List<Profile> oldProfiles,
    List<Script> oldScripts,
    bool override,
  ) {
    final affected = {
      ...profileIds,
      if (override) ...oldProfiles.map((row) => row.id),
    };
    final targets = <String, List<int>?>{
      for (final id in affected) 'owner:$id': null,
      if (bundle.providerCachePolicy ==
          ProviderCachePolicy.invalidateRestoredProfiles)
        for (final id in affected)
          'provider:$id': utf8.encode(_RestoreJournal._nonce()),
      if (override)
        for (final row in oldProfiles) 'profile:${row.id}': null,
      if (override && bundle.scope == RestoreScope.all)
        for (final row in oldScripts) 'script:${row.id}': null,
      if (bundle.replaceWorkerUnifiedArchive &&
          paths.workerUnifiedArchivePath != null)
        'archive': bundle.workerUnifiedArchive,
    };
    for (final file in bundle.files) {
      // _validate already matched this path against the exact row set.
      final path = file.relativePath;
      final id = p.posix.basenameWithoutExtension(path);
      targets[path.startsWith('scripts/') ? 'script:$id' : 'profile:$id'] =
          file.bytes;
    }
    return targets;
  }

  Future<void> _validate(RestoreBundle bundle) async {
    if (bundle.profiles.isEmpty) {
      throw const RestoreValidationException('backup contains no profiles');
    }
    _requireUnique(bundle.profiles.map((e) => e.id), 'profile id');
    _requireUnique(bundle.scripts.map((e) => e.id), 'script id');
    _requireUnique(bundle.rules.map((e) => e.id), 'rule id');
    _requireUnique(bundle.files.map((e) => e.relativePath), 'file path');
    if (bundle.workerUnifiedArchive != null &&
        paths.workerUnifiedArchivePath == null) {
      throw const RestoreValidationException(
        'Worker unified archive storage is not configured',
      );
    }

    final profileIds = bundle.profiles.map((e) => e.id).toSet();
    final scriptIds = bundle.scripts.map((e) => e.id).toSet();
    if (bundle.scope == RestoreScope.profilesOnly) {
      scriptIds.addAll(
        (await database.scriptsDao.query().get()).map((script) => script.id),
      );
    }
    final ruleIds = bundle.rules.map((e) => e.id).toSet();
    if (bundle.currentProfileId != null &&
        !profileIds.contains(bundle.currentProfileId)) {
      throw const RestoreValidationException(
        'current profile does not exist in the backup',
      );
    }
    for (final profile in bundle.profiles) {
      if (profile.scriptId != null && !scriptIds.contains(profile.scriptId)) {
        throw RestoreValidationException(
          'profile ${profile.id} references missing script ${profile.scriptId}',
        );
      }
      StagedRestoreFile? file;
      for (final candidate in bundle.files) {
        if (candidate.relativePath == 'profiles/${profile.id}.yaml') {
          file = candidate;
          break;
        }
      }
      if (file == null || file.bytes.isEmpty) {
        throw RestoreValidationException(
          'profile ${profile.id} has no non-empty yaml file',
        );
      }
      await validateProfileYaml?.call(profile.id, file.bytes);
    }
    final scriptsById = {
      for (final script in bundle.scripts) script.id: script,
    };
    final scriptFiles = <int, StagedRestoreFile>{};
    for (final file in bundle.files) {
      final match = RegExp(
        r'^scripts/(\d+)\.js$',
      ).firstMatch(file.relativePath);
      if (match != null) {
        scriptFiles[int.parse(match.group(1)!)] = file;
      }
    }
    for (final script in scriptsById.values) {
      final file = scriptFiles[script.id];
      if (file == null || file.bytes.isEmpty) {
        throw RestoreValidationException(
          'script ${script.id} has no non-empty JavaScript file',
        );
      }
    }
    for (final scriptId in scriptFiles.keys) {
      if (!scriptsById.containsKey(scriptId)) {
        throw RestoreValidationException(
          'JavaScript file references missing script $scriptId',
        );
      }
    }
    for (final link in bundle.links) {
      if (!ruleIds.contains(link.ruleId)) {
        throw RestoreValidationException(
          'rule link references missing rule ${link.ruleId}',
        );
      }
      if (link.profileId != null && !profileIds.contains(link.profileId)) {
        throw RestoreValidationException(
          'rule link references missing profile ${link.profileId}',
        );
      }
    }
    for (final group in bundle.proxyGroups) {
      if (group.profileId != null && !profileIds.contains(group.profileId)) {
        throw RestoreValidationException(
          'proxy group references missing profile ${group.profileId}',
        );
      }
    }
    final allowed = {
      for (final id in profileIds) 'profiles/$id.yaml',
      if (bundle.scope == RestoreScope.all)
        for (final script in bundle.scripts) 'scripts/${script.id}.js',
    };
    for (final file in bundle.files) {
      if (!allowed.contains(file.relativePath)) {
        throw const RestoreValidationException('file outside restored rows');
      }
    }
  }

  void _requireUnique(Iterable<Object> values, String label) {
    final seen = <Object>{};
    for (final value in values) {
      if (!seen.add(value)) {
        throw RestoreValidationException('duplicate $label: $value');
      }
    }
  }
}
