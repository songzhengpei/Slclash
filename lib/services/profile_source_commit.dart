import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fl_clash/common/constant.dart' show profilesDirectoryName;
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:path/path.dart' as p;

import 'profile_source_mutation.dart';

part 'profile_source_journal.dart';

File profileOwnerFile(String home, int id) =>
    File(p.join(home, '.runtime-owners', '$id'));

/// Created once per source lifetime, before materialization. A restore or
/// deletion invalidates any old materialization, even for the same numeric id.
Future<String> captureProfileOwner(String home, int id) =>
    profileSourceMutationOwner.readCommitted(id, () => _ensureOwner(home, id));

/// Caller holds the source gate. Preview must never create or repair a marker.
Future<String?> readProfileOwner(String home, int id) async {
  final file = profileOwnerFile(home, id);
  if (!await _fileExists(file) || await file.length() != 32) return null;
  final value = String.fromCharCodes(await file.readAsBytes());
  return RegExp(r'^[a-f0-9]{32}$').hasMatch(value) ? value : null;
}

Future<String> _ensureOwner(String home, int id) async {
  await requireSettledProfileSource(home, id);
  final file = profileOwnerFile(home, id);
  await _directoryExists(file.parent);
  final existing = await readProfileOwner(home, id);
  if (existing != null) return existing;
  final value = _randomToken();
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

String _randomToken() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

Future<void> deleteProfileAndOwner(
  Database db,
  String home,
  int id, {
  void Function(String)? onProgress,
}) async {
  final journal = _ProfileSourceJournal(db, home, id);
  await journal.run<void>(
    nextDigest: null,
    rotate: true,
    update: () => db.deleteProfileLifetime(id),
    staged: null,
    onProgress: onProgress,
  );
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
  void Function(String)? onProgress,
}) async {
  final digest = sha256.convert(bytes);
  final home = target.parent.parent.path;
  final journal = _ProfileSourceJournal(db, home, input.id);
  if (!p.equals(target.path, journal.source.path)) throw _unsettled;
  final rotate = original == null || input.url != original.url;
  return journal.run<Profile>(
    nextDigest: digest.toString(),
    rotate: rotate,
    staged: staged,
    onProgress: onProgress,
    update: () async {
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
      return merged;
    },
  );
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
  await requireSettledProfileSource(home, profileId);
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

/// Returns a copy of [selectedMap] with stale group keys and stale member
/// selections removed against confirmed non-empty runtime [groups].
///
/// Returns null when [groups] is empty or no entries need pruning. Valid
/// selections (including empty-string explicit default resets and hidden
/// subgroup members present in a parent group's member list) are preserved.
Map<String, String>? pruneStaleSelectedMap(
  Map<String, String> selectedMap,
  List<Group> groups,
) {
  if (selectedMap.isEmpty || groups.isEmpty) return null;
  final membersByGroup = <String, Set<String>>{
    for (final group in groups)
      group.name: group.all.map((proxy) => proxy.name).toSet(),
  };
  final pruned = <String, String>{};
  var changed = false;
  for (final entry in selectedMap.entries) {
    final members = membersByGroup[entry.key];
    if (members == null) {
      changed = true;
      continue;
    }
    if (members.isEmpty ||
        (members.length == 1 && members.contains('COMPATIBLE'))) {
      pruned[entry.key] = entry.value;
      continue;
    }
    if (entry.value.isNotEmpty && !members.contains(entry.value)) {
      changed = true;
      continue;
    }
    pruned[entry.key] = entry.value;
  }
  return changed ? pruned : null;
}

/// Conservatively removes stale entries from the persisted [selectedMap] after
/// a runtime configuration has been confirmed active with non-empty [groups].
/// Returns the removed group keys when the row was updated, or empty otherwise.
Future<List<String>> pruneConfirmedSelections({
  required Database db,
  required String home,
  required int profileId,
  required String owner,
  required List<Group> groups,
  required void Function(Map<String, String>) publish,
}) {
  if (groups.isEmpty) return Future.value(const []);
  return profileSourceMutationOwner.readCommitted(profileId, () async {
    await requireSettledProfileSource(home, profileId);
    final marker = profileOwnerFile(home, profileId);
    if (!await marker.exists() || await marker.readAsString() != owner) {
      return const <String>[];
    }
    List<String> removed = const [];
    final pruned = await db.transaction(() async {
      final row = await (db.select(
        db.profiles,
      )..where((item) => item.id.equals(profileId))).getSingleOrNull();
      if (row == null) return null;
      final selected = row.toProfile().selectedMap;
      final updated = pruneStaleSelectedMap(selected, groups);
      if (updated == null) return null;
      removed = selected.keys
          .where((key) => !updated.containsKey(key))
          .toList(growable: false);
      final changed =
          await (db.update(db.profiles)
                ..where((item) => item.id.equals(profileId)))
              .write(ProfilesCompanion(selectedMap: Value(updated)));
      if (changed != 1) throw const ProfileSourceMutationSuperseded();
      return updated;
    });
    if (pruned != null) publish(pruned);
    return removed;
  });
}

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
