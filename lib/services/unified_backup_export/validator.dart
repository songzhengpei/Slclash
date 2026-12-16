import 'dart:typed_data';

import 'package:fl_clash/services/backup/backup_format_detector.dart';
import 'package:fl_clash/services/backup/backup_limits.dart';
import 'package:fl_clash/services/backup/worker_v1_parser.dart';

import 'models.dart';

const _limits = BackupLimits();

void validateUnifiedProfileCount(int count) {
  // Three shared YAML files, one manifest and four entries per profile.
  if (4 + 4 * count > _limits.maxEntries) {
    throw const BackupFormatException(
      BackupErrorCode.tooManyEntries,
      'Too many profiles for a unified backup',
    );
  }
}

void validateUnifiedInputSize(List<UnifiedExportProfile> profiles) {
  validateUnifiedProfileCount(profiles.length);
  validateUnifiedSourceSizes(profiles.map((p) => p.yaml.length));
}

void validateUnifiedSourceSizes(Iterable<int> sizes) {
  // Every profile is stored under both profiles/ and providers/.
  _checkPayloadSize(sizes.expand((size) => [size, size]));
}

void validateUnifiedOutputSize(
  Map<String, List<int>> files,
  List<int> manifest,
) {
  if (manifest.length > _limits.maxManifestBytes ||
      files['profiles.yaml']!.length > _limits.maxProfilesBytes) {
    throw const BackupFormatException(
      BackupErrorCode.entryTooLarge,
      'Unified backup metadata exceeds its size limit',
    );
  }
  _checkPayloadSize([
    manifest.length,
    for (final file in files.values) file.length,
  ]);
}

void _checkPayloadSize(Iterable<int> sizes) {
  var total = 0;
  for (final size in sizes) {
    if (size > _limits.maxEntryBytes) {
      throw const BackupFormatException(
        BackupErrorCode.entryTooLarge,
        'Backup entry exceeds the size limit',
      );
    }
    total += size;
  }
  if (total > _limits.maxExtractedBytes) {
    throw const BackupFormatException(
      BackupErrorCode.extractedDataTooLarge,
      'Backup exceeds the extracted size limit',
    );
  }
  // This exporter uses ZIP level 0, so the payload alone is a lower bound.
  // The parser checks the actual archive size including ZIP overhead.
  if (total > _limits.maxArchiveBytes) {
    throw const BackupFormatException(
      BackupErrorCode.archiveTooLarge,
      'Backup archive exceeds the size limit',
    );
  }
}

void validateUnifiedArchive(
  Uint8List bytes, {
  required List<UnifiedIdentity> identities,
  required String current,
}) {
  // The parser already ran SafeZipReader. Reuse the extracted files instead
  // of decoding the entire archive again in the format detector.
  final parsed = const WorkerV1Parser().parse(bytes);
  final format = const BackupFormatDetector().detectFiles(parsed.files);
  if (format != BackupFormat.workerUnifiedV1) {
    throw const BackupFormatException(
      BackupErrorCode.unsupportedFormat,
      'Exported backup is not a unified archive',
    );
  }
  final airports = parsed.manifest.airports;
  if (airports.length != identities.length ||
      parsed.profilesYaml['current'] != current) {
    throw const BackupFormatException(
      BackupErrorCode.invalidProfiles,
      'Exported backup does not match the selected profiles',
    );
  }
  for (final (index, identity) in identities.indexed) {
    final airport = airports[index];
    if (airport['profileUid'] != identity.profileUid ||
        airport['subscriptionId'] != identity.subscriptionId ||
        airport['slug'] != identity.slug) {
      throw const BackupFormatException(
        BackupErrorCode.invalidProfiles,
        'Exported backup profile identity mismatch',
      );
    }
  }
}

void validateUnifiedFiles(
  Map<String, List<int>> files,
  List<Map<String, Object?>> airports,
) {
  final expected = <String>{'config.yaml', 'verge.yaml', 'profiles.yaml'};
  for (final airport in airports) {
    final slug = airport['slug'] as String;
    final uid = airport['profileUid'] as String;
    expected.addAll([
      'profiles/$uid.yaml',
      'providers/$slug/provider.yaml',
      'providers/$slug/profile.yaml',
      'providers/$slug/meta.json',
    ]);
  }
  if (files.keys.toSet().difference(expected).isNotEmpty ||
      expected.difference(files.keys.toSet()).isNotEmpty) {
    throw StateError('Unified V1 file set violates the archive contract');
  }
}
