import 'dart:async';
import 'dart:io';

import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';

enum BackupTransfer {
  save(
    DiagnosticOperation.backupSave,
    DiagnosticEvent.backupSaved,
    DiagnosticEvent.backupSaveFailed,
  ),
  upload(
    DiagnosticOperation.backupUpload,
    DiagnosticEvent.backupUploaded,
    DiagnosticEvent.backupUploadFailed,
  ),
  read(
    DiagnosticOperation.restoreRead,
    DiagnosticEvent.restoreRead,
    DiagnosticEvent.restoreReadFailed,
  ),
  download(
    DiagnosticOperation.restoreDownload,
    DiagnosticEvent.restoreDownloaded,
    DiagnosticEvent.restoreDownloadFailed,
  );

  const BackupTransfer(this.operation, this.success, this.failure);
  final DiagnosticOperation operation;
  final DiagnosticEvent success;
  final DiagnosticEvent failure;
}

/// The picker treats every non-null string as completion. Empty strings
/// cannot establish a confirmed save for diagnostics.
Future<bool> observeBackupSave(
  DiagnosticScope scope,
  Future<String?> Function() save,
) async {
  var completed = false;
  await observeBackupTransfer(scope, BackupTransfer.save, () async {
    final value = await save();
    completed = value != null;
    return value?.isNotEmpty;
  });
  return completed;
}

/// Only the picker returns null on cancellation. A missing acknowledgement
/// after a remote write cannot tell us whether the server received the file.
Future<bool> observeBackupTransfer(
  DiagnosticScope scope,
  BackupTransfer transfer,
  Future<bool?> Function() run,
) async {
  final operation = scope.begin(transfer.operation);
  final watch = Stopwatch()..start();
  var result = transfer.failure;
  try {
    final receipt = await run();
    if (receipt == true) {
      result = transfer.success;
    } else if (transfer == BackupTransfer.save) {
      result = receipt == null
          ? DiagnosticEvent.backupSaveCancelled
          : DiagnosticEvent.backupSaveUnknown;
    }
    return receipt == true;
  } catch (error) {
    if (transfer == BackupTransfer.upload &&
        (error is TimeoutException || error is SocketException)) {
      result = DiagnosticEvent.backupSaveUnknown;
    }
    rethrow;
  } finally {
    operation.finish(result, durationMs: watch.elapsedMilliseconds);
  }
}
