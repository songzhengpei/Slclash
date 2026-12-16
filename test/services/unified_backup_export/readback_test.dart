import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/services/backup/backup_format_detector.dart';
import 'package:fl_clash/services/backup/backup_limits.dart';
import 'package:fl_clash/services/backup/safe_zip_reader.dart';
import 'package:fl_clash/services/backup/worker_v1_parser.dart';
import 'package:fl_clash/services/unified_backup_export/exporter.dart';
import 'package:fl_clash/services/unified_backup_export/identity.dart';
import 'package:fl_clash/services/unified_backup_export/models.dart';
import 'package:fl_clash/services/unified_backup_export/validator.dart';
import 'package:flutter_test/flutter_test.dart';

UnifiedExportInput _input(
  int count, {
  Uint8List? yaml,
  String version = '1.0.0',
}) => UnifiedExportInput(
  profiles: List.generate(
    count,
    (index) => UnifiedExportProfile(
      androidId: index + 1,
      name: 'Local $index',
      sourceUrl: '',
      updated: 0,
      autoUpdate: false,
      localFile: true,
      updateIntervalMinutes: 120,
      yaml:
          yaml ?? utf8.encode('proxies: [{name: node$index, type: direct}]\n'),
    ),
  ),
  currentAndroidId: count,
  generatorVersion: version,
  createdAt: DateTime.utc(2026, 12, 16),
);

Matcher _failsWith(BackupErrorCode code) => throwsA(
  isA<BackupFormatException>().having((error) => error.code, 'code', code),
);

void main() {
  const exporter = UnifiedV1Exporter();
  const limits = BackupLimits();

  test('127 profiles fill the entry budget and can be read back', () {
    final bytes = exporter.build(_input(127));
    expect(
      const BackupFormatDetector().detectBytes(bytes),
      BackupFormat.workerUnifiedV1,
    );
    final package = const WorkerV1Parser().parse(bytes);
    expect(package.files, hasLength(limits.maxEntries));
    expect(package.manifest.airports, hasLength(127));
    expect(
      package.profilesYaml['current'],
      deriveUnifiedIdentity(127).profileUid,
    );
  });

  test('rejects a 128th profile before processing even malformed YAML', () {
    expect(
      () => exporter.build(_input(128)),
      _failsWith(BackupErrorCode.tooManyEntries),
    );
    expect(
      () => exporter.build(_input(128, yaml: Uint8List(0))),
      _failsWith(BackupErrorCode.tooManyEntries),
    );
  });

  test('accounts for both profile copies before parsing oversized input', () {
    final oversized = Uint8List(limits.maxEntryBytes + 1);
    expect(
      () => exporter.build(_input(1, yaml: oversized)),
      _failsWith(BackupErrorCode.entryTooLarge),
    );
    final large = Uint8List.sublistView(
      oversized,
      0,
      limits.maxArchiveBytes ~/ 2 + 1,
    );
    expect(
      () => exporter.build(_input(1, yaml: large)),
      _failsWith(BackupErrorCode.archiveTooLarge),
    );
    expect(
      () => exporter.build(_input(4, yaml: large)),
      _failsWith(BackupErrorCode.extractedDataTooLarge),
    );
  });

  test('applies the separate manifest and profiles YAML byte limits', () {
    final files = {'profiles.yaml': Uint8List(limits.maxProfilesBytes)};
    final manifest = Uint8List(limits.maxManifestBytes);
    validateUnifiedOutputSize(files, manifest);
    expect(
      () => validateUnifiedOutputSize(
        files,
        Uint8List(limits.maxManifestBytes + 1),
      ),
      _failsWith(BackupErrorCode.entryTooLarge),
    );
    files['profiles.yaml'] = Uint8List(limits.maxProfilesBytes + 1);
    expect(
      () => validateUnifiedOutputSize(files, manifest),
      _failsWith(BackupErrorCode.entryTooLarge),
    );
  });

  test('build refuses a well-formed ZIP that the current parser rejects', () {
    expect(
      () => exporter.build(_input(1, version: '9.9.9')),
      _failsWith(BackupErrorCode.invalidManifest),
    );
  });

  test(
    'readback rejects truncation and a different count, selection or identity',
    () {
      final bytes = exporter.build(_input(1));
      final identity = deriveUnifiedIdentity(1);
      final wrong = deriveUnifiedIdentity(2);
      void check(
        Uint8List input,
        List<UnifiedIdentity> expected,
        String selected,
      ) {
        validateUnifiedArchive(input, identities: expected, current: selected);
      }

      expect(
        () => check(Uint8List.sublistView(bytes, 0, 8), [
          identity,
        ], identity.profileUid),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => check(bytes, [identity, wrong], identity.profileUid),
        _failsWith(BackupErrorCode.invalidProfiles),
      );
      expect(
        () => check(bytes, [identity], wrong.profileUid),
        _failsWith(BackupErrorCode.invalidProfiles),
      );
      expect(
        () => check(bytes, [wrong], identity.profileUid),
        _failsWith(BackupErrorCode.invalidProfiles),
      );
    },
  );

  test('readback contents are immutable and owned by the reader', () {
    final bytes = exporter.build(_input(1));
    final files = const SafeZipReader().read(bytes).files;
    final manifest = files['manifest.json']!;
    final original = utf8.decode(manifest);
    bytes.fillRange(0, bytes.length, 0);
    expect(utf8.decode(manifest), original);
    expect(() => manifest[0] = 0, throwsUnsupportedError);
    expect(
      const BackupFormatDetector().detectFiles(files),
      BackupFormat.workerUnifiedV1,
    );
  });
}
