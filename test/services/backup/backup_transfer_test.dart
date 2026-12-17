import 'dart:async';
import 'dart:io';

import 'package:fl_clash/services/backup/backup_transfer.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final events = <DiagnosticEvent>[];
  setUp(() {
    events.clear();
    BetaDiagnostics.observerForTesting = (event, _) => events.add(event);
  });
  tearDown(() => BetaDiagnostics.observerForTesting = null);
  Future<bool> run(BackupTransfer kind, Future<bool?> Function() work) =>
      observeBackupTransfer(BetaDiagnostics.scope(), kind, work);

  test(
    'picker cancellation and missing confirmation never count as saved',
    () async {
      Future<bool> save(String? result) =>
          observeBackupSave(BetaDiagnostics.scope(), () async => result);
      expect(await save(null), isFalse);
      expect(await save(''), isTrue);
      expect(await save('saved'), isTrue);
      expect(events, [
        DiagnosticEvent.backupSaveCancelled,
        DiagnosticEvent.backupSaveUnknown,
        DiagnosticEvent.backupSaved,
      ]);
    },
  );
  test(
    'write failure, upload timeout and invalid input keep their original errors',
    () async {
      const disk = FileSystemException();
      final timeout = TimeoutException('timeout');
      const invalid = FormatException();
      await expectLater(
        run(BackupTransfer.save, () async => throw disk),
        throwsA(same(disk)),
      );
      await expectLater(
        run(BackupTransfer.upload, () async => throw timeout),
        throwsA(same(timeout)),
      );
      await expectLater(
        run(BackupTransfer.read, () async => throw invalid),
        throwsA(same(invalid)),
      );
      expect(events, [
        DiagnosticEvent.backupSaveFailed,
        DiagnosticEvent.backupSaveUnknown,
        DiagnosticEvent.restoreReadFailed,
      ]);
    },
  );

  test('remote success does not imply that a restore was applied', () async {
    expect(await run(BackupTransfer.upload, () async => true), isTrue);
    expect(await run(BackupTransfer.download, () async => true), isTrue);
    expect(events, [
      DiagnosticEvent.backupUploaded,
      DiagnosticEvent.restoreDownloaded,
    ]);
  });
}
