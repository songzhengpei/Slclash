import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:path/path.dart' as p;

import 'profile_source_mutation.dart';

File profileOwnerFile(String home, int id) =>
    File(p.join(home, '.runtime-owners', '$id'));

/// Created once per source lifetime, before materialization. A restore or
/// deletion invalidates any old materialization, even for the same numeric id.
Future<String> captureProfileOwner(String home, int id) =>
    profileSourceMutationOwner.readCommitted(id, () => _ensureOwner(home, id));

Future<String> _ensureOwner(String home, int id) async {
  final file = profileOwnerFile(home, id);
  if (await file.exists()) {
    final value = await file.readAsString();
    if (RegExp(r'^[a-f0-9]{32}$').hasMatch(value)) return value;
  }
  final random = Random.secure();
  final value = List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  await file.parent.create(recursive: true);
  final stage = File('${file.path}.$value.tmp');
  try {
    await stage.writeAsString(value, flush: true);
    await stage.rename(file.path);
  } finally {
    if (await stage.exists()) await stage.delete();
  }
  return value;
}

/// Called inside the source gate after SQLite committed a replacement.
/// A missing marker already fails closed. A fresh marker additionally allows
/// native storage to reclaim the old snapshot without confusing an in-flight
/// transaction with a completed deletion.
Future<void> retireProfileOwner(String home, int id) async {
  try {
    await _ensureOwner(home, id);
  } on FileSystemException {
    // The next capture retries generation.
  }
}

Future<void> deleteProfileAndOwner(Database db, String home, int id) async {
  final marker = profileOwnerFile(home, id);
  if (!await marker.exists()) {
    await db.deleteProfileLifetime(id);
    return;
  }
  final undo = await marker.parent.createTemp('.delete-');
  final backup = File(p.join(undo.path, 'owner'));
  var retain = false;
  try {
    await marker.rename(backup.path);
    try {
      await db.deleteProfileLifetime(id);
    } catch (failure) {
      try {
        if (await marker.exists()) throw StateError('Profile owner changed');
        await backup.rename(marker.path);
      } catch (_) {
        retain = true;
        throw ProfileSourceRollbackFailure(failure, undo.path);
      }
      rethrow;
    }
    await retireProfileOwner(home, id);
  } finally {
    if (!retain) {
      try {
        await undo.delete(recursive: true);
      } on FileSystemException {
        // The authoritative row and marker already agree.
      }
    }
  }
}

Future<void> invalidateProfileOwner(String home, int id) async {
  final marker = profileOwnerFile(home, id);
  if (await marker.exists()) await marker.delete();
}

class ProfileSourceRollbackFailure implements Exception {
  const ProfileSourceRollbackFailure(this.failure, this.recoveryPath);
  final Object failure;
  final String recoveryPath;
  @override
  String toString() => 'Profile source compensation failed: $failure';
}

/// Caller holds this profile's source gate. Make the row visible only after
/// the staged file was installed. The transaction future includes COMMIT.
/// Keep an undo copy on the same volume until that acknowledgement arrives.
Future<Profile> commitProfileSource({
  required Database db,
  required File target,
  required StagedProfileFile staged,
  required List<int> bytes,
  required Profile input,
  required Profile? original,
  required bool edit,
  ProfileSourceResponse? response,
}) async {
  final digest = sha256.convert(bytes);
  final home = target.parent.parent.path;
  final marker = profileOwnerFile(home, input.id);
  final rotate = original == null || input.url != original.url;
  final undo = await target.parent.createTemp('.source-');
  final prior = File(p.join(undo.path, 'old'));
  final priorOwner = File(p.join(undo.path, 'owner'));
  var published = false;
  var invalidated = false;
  var retain = false;
  late final Profile committed;
  try {
    if (await target.exists()) await target.copy(prior.path);
    if (rotate && await marker.exists()) await marker.copy(priorOwner.path);
    committed = await db.transaction(() async {
      final raw = await (db.select(
        db.profiles,
      )..where((r) => r.id.equals(input.id))).getSingleOrNull();
      final latest = raw?.toProfile();
      if ((original == null) != (latest == null) ||
          latest?.url != original?.url ||
          (!edit && latest?.url != input.url)) {
        throw const ProfileSourceMutationSuperseded();
      }
      // A different URL starts a different source lifetime, even when the
      // profile ID and all group names are reused. Never replay the old map.
      final base = latest == null
          ? input.copyWith(selectedMap: const {}, computedSelectedMap: const {})
          : edit
          ? latest.copyWith(
              url: input.url,
              selectedMap: rotate ? const {} : latest.selectedMap,
              computedSelectedMap: rotate
                  ? const {}
                  : latest.computedSelectedMap,
              label: input.label,
              autoUpdate: input.autoUpdate,
              autoUpdateDuration: input.autoUpdateDuration,
            )
          : latest;
      final now = DateTime.now();
      final candidate = response == null
          ? base.copyWith(lastUpdateDate: now, subscriptionInfo: null)
          : mergeRemoteProfileResponse(base, response, updatedAt: now);
      final merged = (await db.profilesDao.query().get()).optimizeLabel(
        candidate,
      );
      if (latest == null) {
        await db.into(db.profiles).insert(merged.toCompanion());
      } else {
        final changed =
            await (db.update(db.profiles)..where(
                  (r) => r.id.equals(input.id) & r.url.equals(latest.url),
                ))
                .write(
                  ProfilesCompanion(
                    label: Value(merged.label),
                    url: Value(merged.url),
                    selectedMap: rotate
                        ? const Value({})
                        : const Value.absent(),
                    computedSelectedMap: rotate
                        ? const Value({})
                        : const Value.absent(),
                    autoUpdate: Value(merged.autoUpdate),
                    autoUpdateDurationMillis: Value(
                      merged.autoUpdateDuration.inMilliseconds,
                    ),
                    subscriptionInfo: Value(merged.subscriptionInfo),
                    lastUpdateDate: Value(now),
                  ),
                );
        if (changed != 1) throw const ProfileSourceMutationSuperseded();
      }
      if (rotate) {
        await invalidateProfileOwner(home, input.id);
        invalidated = true;
      }
      await staged.commit();
      published = true;
      return merged;
    });
  } catch (failure) {
    try {
      if (published) {
        // Never compensate over a different file written outside this gate.
        if (await sha256.bind(target.openRead()).first != digest) {
          throw StateError('Profile source changed during compensation');
        }
        if (await prior.exists()) {
          await prior.rename(target.path);
        } else {
          await target.delete();
        }
      }
      if (invalidated && await priorOwner.exists() && !await marker.exists()) {
        await priorOwner.rename(marker.path);
      }
    } catch (_) {
      retain = true;
      throw ProfileSourceRollbackFailure(failure, undo.path);
    }
    rethrow;
  } finally {
    if (!retain) {
      try {
        await undo.delete(recursive: true);
      } on FileSystemException {
        // Temporary cleanup cannot change the result of SQLite COMMIT.
      }
    }
  }
  if (rotate) await retireProfileOwner(home, input.id);
  return committed;
}

/// A form may predate a refresh or a selection change. Apply only fields
/// owned by that form to the current source identity.
Profile? applyProfileForm(Profile? current, Profile form) {
  if (current == null || current.id != form.id || current.url != form.url) {
    return null;
  }
  return current.copyWith(
    label: form.label,
    autoUpdate: form.autoUpdate,
    autoUpdateDuration: form.autoUpdateDuration,
  );
}

/// Only mirror values already confirmed by the service. Never write a stale
/// copy of the entire profile or recreate an entry deleted during the IPC.
Future<void> commitConfirmedSelections({
  required Database db,
  required String home,
  required int profileId,
  required String owner,
  required Map<String, String> choices,
  required void Function(Map<String, String>) publish,
}) => profileSourceMutationOwner.readCommitted(profileId, () async {
  final marker = profileOwnerFile(home, profileId);
  if (!await marker.exists() || await marker.readAsString() != owner) return;
  final merged = await db.transaction(() async {
    final row = await (db.select(
      db.profiles,
    )..where((item) => item.id.equals(profileId))).getSingleOrNull();
    if (row == null) return null;
    final selected = row.toProfile().selectedMap;
    if (choices.entries.every((entry) => selected[entry.key] == entry.value)) {
      return selected;
    }
    final updated = {...selected, ...choices};
    final changed =
        await (db.update(db.profiles)
              ..where((item) => item.id.equals(profileId)))
            .write(ProfilesCompanion(selectedMap: Value(updated)));
    if (changed != 1) throw const ProfileSourceMutationSuperseded();
    return updated;
  });
  if (merged != null) publish(merged);
});

/// Only publish the metadata actually edited. A delayed write must never
/// upsert a deleted row, change a URL, or rewind the source timestamp/quota.
Future<void> writeProfileMetadata(
  Database db,
  Profile current,
  Profile next,
) async {
  if (current.id != next.id || current.url != next.url || current == next) {
    return;
  }
  Value<T> change<T>(T old, T value) =>
      old == value ? Value<T>.absent() : Value<T>(value);
  await (db.update(db.profiles)..where(
        (row) => row.id.equals(current.id) & row.url.equals(current.url),
      ))
      .write(
        ProfilesCompanion(
          label: change(current.label, next.label),
          autoUpdate: change(current.autoUpdate, next.autoUpdate),
          autoUpdateDurationMillis: change(
            current.autoUpdateDuration.inMilliseconds,
            next.autoUpdateDuration.inMilliseconds,
          ),
          computedSelectedMap: change(
            current.computedSelectedMap,
            next.computedSelectedMap,
          ),
          currentGroupName: change(
            current.currentGroupName,
            next.currentGroupName,
          ),
          unfoldSet: change(current.unfoldSet, next.unfoldSet),
          overwriteType: change(current.overwriteType, next.overwriteType),
          scriptId: change(current.scriptId, next.scriptId),
        ),
      );
}
