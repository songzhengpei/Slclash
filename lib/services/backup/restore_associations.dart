import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/unified_backup_export/identity.dart';
import 'package:path/path.dart' as p;

import 'restore_bundle.dart';
import 'restore_service.dart';

// An archive UID alone is not proof of ownership of a local policy.
Future<RestoreBundle> planRestoreAssociations(
  RestoreBundle input, {
  required Database database,
  required RestorePaths paths,
  required bool override,
}) async {
  final subscriptions = input.scope == RestoreScope.profilesOnly;
  if (!subscriptions && override) return input;
  final existing = await database.profilesDao.query().get();
  final byId = {for (final row in existing) row.id: row};
  final incomingIds = input.profiles.map((row) => row.id).toSet();
  if (incomingIds.length != input.profiles.length ||
      (input.currentProfileId != null &&
          !incomingIds.contains(input.currentProfileId))) {
    throw const RestoreValidationException('invalid profile identity');
  }
  final files = {for (final f in input.files) f.relativePath: f.bytes};
  final incoming = <int, String>{};
  for (final row in input.profiles) {
    final bytes = files['profiles/${row.id}.yaml'];
    if (bytes == null) {
      throw const RestoreValidationException('missing profile content');
    }
    incoming[row.id] = row.url.isEmpty
        ? sha256.convert(bytes).toString()
        : _source(row.url);
  }

  final needsFiles = input.profiles.any((row) => row.url.isEmpty);
  Future<Map<int, String>> localSources() async {
    final found = <int, String>{};
    for (final row in existing) {
      if (row.url.isNotEmpty) {
        found[row.id] = _source(row.url);
      } else if (needsFiles) {
        final hash = await _hash(paths.profilesDirectory, '${row.id}.yaml');
        if (hash != null) found[row.id] = hash;
      }
    }
    return found;
  }

  final sources = await localSources();
  final reserved = {...byId.keys, ...await _linkedIds(database)};
  final newIds = <int>{};
  final remap = <int, int>{};
  final profiles = <Profile>[];
  var nextOrder = existing.fold<int>(
    0,
    (n, row) => (row.order ?? -1) >= n ? row.order! + 1 : n,
  );
  var nextId = 1;
  for (final row in input.profiles) {
    final source = incoming[row.id]!;
    final matches = sources.keys.where((id) => sources[id] == source);
    Profile? old;
    if (source.isNotEmpty && matches.isNotEmpty) {
      if (matches.length != 1 ||
          incoming.values.where((key) => key == source).length != 1) {
        throw const RestoreValidationException('ambiguous profile source');
      }
      final candidate = byId[matches.single]!;
      // Local files require both identical bytes and an original or derived ID.
      if (row.url.isNotEmpty ||
          row.id == candidate.id ||
          (input.sourceFormat == BackupSourceFormat.workerUnifiedV1 &&
              deriveUnifiedIdentity(candidate.id).profileUid ==
                  'R${row.id.toRadixString(16).padLeft(8, '0')}')) {
        old = candidate;
      }
    }
    if (!subscriptions) {
      // Native policy archives own their links. Never redirect an ID that
      // other tables in the package reference.
      if (reserved.contains(row.id) && old?.id != row.id) {
        throw const RestoreValidationException('profile merge conflict');
      }
      if (!reserved.contains(row.id)) newIds.add(row.id);
      profiles.add(row);
    } else if (old != null) {
      profiles.add(
        row.copyWith(
          id: old.id,
          currentGroupName: old.currentGroupName,
          selectedMap: old.selectedMap,
          computedSelectedMap: old.computedSelectedMap,
          unfoldSet: old.unfoldSet,
          overwriteType: old.overwriteType,
          scriptId: old.scriptId,
          order: override ? row.order : old.order,
        ),
      );
    } else {
      var id = row.id;
      if (reserved.contains(id)) {
        while (reserved.contains(nextId) || incomingIds.contains(nextId)) {
          nextId++;
        }
        id = nextId++;
      }
      newIds.add(id);
      profiles.add(
        row.copyWith(id: id, order: override ? row.order : nextOrder++),
      );
    }
    remap[row.id] = profiles.last.id;
  }

  // The commit transaction already rechecks profile rows. Files and detached
  // policy references can change independently of those rows.
  Future<void> verify() async {
    if ((await _linkedIds(database)).any(newIds.contains)) {
      throw const RestoreValidationException('local policy changed');
    }
    if (needsFiles) {
      final current = await localSources();
      for (final row in existing.where((row) => row.url.isEmpty)) {
        if (sources[row.id] != current[row.id]) {
          throw const RestoreValidationException('local profile changed');
        }
      }
    }
    if (!subscriptions) {
      await _verifyPolicyMerge(database, paths, input, existing);
    } else {
      for (final id
          in profiles.map((row) => row.scriptId).whereType<int>().toSet()) {
        if (await _hash(paths.scriptsDirectory, '$id.js') == null) {
          throw const RestoreValidationException('local script unavailable');
        }
      }
    }
  }

  return RestoreBundle(
    sourceFormat: input.sourceFormat,
    scope: input.scope,
    profiles: profiles,
    matchedAgainst: existing,
    verifyLocalAssociations: verify,
    currentProfileId: remap[input.currentProfileId],
    scripts: input.scripts,
    rules: input.rules,
    links: input.links,
    proxyGroups: input.proxyGroups,
    files: subscriptions
        ? [
            for (final row in input.profiles)
              StagedRestoreFile(
                relativePath: 'profiles/${remap[row.id]}.yaml',
                bytes: files['profiles/${row.id}.yaml']!,
              ),
          ]
        : input.files,
    config: input.config,
    providerCachePolicy: input.providerCachePolicy,
    workerUnifiedArchive: input.workerUnifiedArchive,
    replaceWorkerUnifiedArchive: input.replaceWorkerUnifiedArchive,
  );
}

// Lowercase only scheme and host. Preserve credentials, explicit port, path,
// query and fragment byte-for-byte, including case and percent escapes.
String _source(String value) {
  final raw = value.trim();
  final uri = Uri.tryParse(raw);
  final match = RegExp(
    r'^(https?://)([^/?#]+)(.*)$',
    caseSensitive: false,
  ).firstMatch(raw);
  if (uri == null || uri.host.isEmpty || match == null) return '';
  final authority = match[2]!;
  final offset = authority.lastIndexOf('@') + 1;
  return '${match[1]!.toLowerCase()}${authority.substring(0, offset)}'
      '${authority.substring(offset).toLowerCase()}${match[3]}';
}

Future<String?> _hash(String directory, String name) async {
  final file = File(p.join(directory, name));
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file ||
      await file.length() == 0) {
    return null;
  }
  return (await sha256.bind(file.openRead()).single).toString();
}

Future<Set<int>> _linkedIds(Database db) async => {
  for (final link in await db.rulesDao.queryAllLinks())
    if (link.profileId != null) link.profileId!,
  for (final group in await db.proxyGroupsDao.queryAll().get())
    if (group.profileId != null) group.profileId!,
};

Future<void> _verifyPolicyMerge(
  Database db,
  RestorePaths paths,
  RestoreBundle input,
  List<Profile> existing,
) async {
  final scripts = {for (final s in await db.scriptsDao.query().get()) s.id: s};
  final files = {for (final f in input.files) f.relativePath: f.bytes};
  for (final incoming in input.scripts) {
    final old = scripts[incoming.id];
    if (old == null && !existing.any((row) => row.scriptId == incoming.id)) {
      continue;
    }
    final filename = '${incoming.id}.js';
    if (old?.label != incoming.label ||
        await _hash(paths.scriptsDirectory, filename) !=
            sha256.convert(files['scripts/$filename']!).toString()) {
      throw const RestoreValidationException('script merge conflict');
    }
  }
  final rules = {for (final r in await db.rulesDao.queryAllRules()) r.id: r};
  // A link may outlive its rule, even for the global policy. Reusing
  // that ID would silently enable a different rule in unrelated profiles.
  final linked = {for (final l in await db.rulesDao.queryAllLinks()) l.ruleId};
  for (final rule in input.rules) {
    final old = rules[rule.id];
    if (old == null && linked.contains(rule.id)) {
      throw const RestoreValidationException('detached rule merge conflict');
    }
    if (old != null && old != rule.copyWith(order: null)) {
      throw const RestoreValidationException('rule merge conflict');
    }
  }
  final groups = {
    for (final g in await db.proxyGroupsDao.queryAll().get()) g.id: g,
  };
  for (final group in input.proxyGroups) {
    final old = groups[group.id];
    if (old != null && old != group.copyWith(order: old.order)) {
      throw const RestoreValidationException('group merge conflict');
    }
  }
}
