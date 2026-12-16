import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/backup/backup_limits.dart';
import 'package:fl_clash/services/profile_source_commit.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:path/path.dart' as p;

import 'exporter.dart';
import 'models.dart';
import 'profile_materializer.dart';
import 'validator.dart';

/// Read the committed rows, source files and Worker identity under one fence.
/// Core normalization can be slow and can itself need a source gate. Release
/// the fence first, then reject any intervening source write or restore, even
/// when it reused an ID and produced identical row values.
Future<Uint8List> buildCommittedBackup({
  required Database db,
  required String profilesDirectory,
  required String workerArchivePath,
  required int? Function() readCurrentId,
  ProviderContentNormalizer? normalizeProviderContent,
  ProfileSourceMutationOwner? owner,
}) async {
  final gate = owner ?? profileSourceMutationOwner;
  final home = p.dirname(profilesDirectory);
  final changed = StateError('Backup sources changed; retry backup');

  Future<void> checkJournals() async {
    await requireSettledProfileSources(home);
    if (await FileSystemEntity.type(
          p.join(home, '.restore-pending'),
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound) {
      throw StateError('Backup restore in progress');
    }
  }

  final snapshot = await gate.readAllCommitted((revision) async {
    await checkJournals();
    final rows = await db.profilesDao.query().get();
    validateUnifiedProfileCount(rows.length);
    // A crash after deleting the selected profile can leave its ID in
    // preferences. Compare the raw ID twice, even if absent. The exporter
    // then falls back to the first surviving profile as before.
    final selected = readCurrentId();

    final sources = [
      for (final row in rows) File(p.join(profilesDirectory, row.fileName)),
    ];
    // Bound the entire batch before retaining all the inputs. The exporter
    // reuses these buffers and checks the final archive including overhead.
    validateUnifiedSourceSizes([
      for (final file in sources) await file.length(),
    ]);
    final bytes = [for (final file in sources) await file.readAsBytes()];
    final archive = File(workerArchivePath);
    Uint8List? trusted;
    final archiveType = await FileSystemEntity.type(
      workerArchivePath,
      followLinks: false,
    );
    if (archiveType != FileSystemEntityType.notFound) {
      if (archiveType != FileSystemEntityType.file) {
        throw StateError('Invalid Worker archive path');
      }
      if (await archive.length() > const BackupLimits().maxArchiveBytes) {
        throw StateError('Worker archive exceeds the size limit');
      }
      trusted = await archive.readAsBytes();
    }
    return (
      revision: revision,
      rows: rows,
      selected: selected,
      bytes: bytes,
      trusted: trusted,
    );
  });

  final profiles = <UnifiedExportProfile>[];
  for (final (index, profile) in snapshot.rows.indexed) {
    final materialized = await materializeProfileForUnifiedExport(
      profileId: profile.id,
      profileBytes: snapshot.bytes[index],
      profilesDirectory: profilesDirectory,
      normalizeProviderContent: normalizeProviderContent,
    );
    final info = profile.subscriptionInfo;
    profiles.add(
      UnifiedExportProfile(
        androidId: profile.id,
        name: profile.realLabel,
        sourceUrl: profile.url,
        yaml: materialized.yaml,
        providerSourceYaml: materialized.providerSourceYaml,
        updated: (profile.lastUpdateDate?.millisecondsSinceEpoch ?? 0) ~/ 1000,
        autoUpdate: profile.realAutoUpdate,
        updateIntervalMinutes: profile.autoUpdateDuration.inMinutes,
        subscriptionInfo: info == null
            ? null
            : {
                'upload': info.upload,
                'download': info.download,
                'total': info.total,
                'expire': info.expire,
              },
        externalProvidersFlattened: materialized.externalProvidersFlattened,
        localFile: profile.type == ProfileType.file,
      ),
    );
  }

  await gate.readAllCommitted((revision) async {
    if (revision != snapshot.revision) throw changed;
    await checkJournals();
    // Metadata edits and reorder operations don't replace source files.
    final rows = await db.profilesDao.query().get();
    if (!const ListEquality<Profile>().equals(snapshot.rows, rows) ||
        readCurrentId() != snapshot.selected) {
      throw changed;
    }
  });

  return const UnifiedV1Exporter().build(
    UnifiedExportInput(
      profiles: profiles,
      currentAndroidId: snapshot.selected,
      trustedArchive: snapshot.trusted,
      generatorVersion: '1.0.0',
    ),
  );
}
