part of '../action.dart';

class BackupRestoreOutcome {
  const BackupRestoreOutcome({
    required this.committed,
    required this.activationSucceeded,
    this.activationError,
    this.providerReadinessStatus,
  });

  final bool committed;
  final bool activationSucceeded;
  final String? activationError;
  final ProviderReadinessStatus? providerReadinessStatus;
}

Future<BackupRestoreOutcome> activateCommittedRestore({
  required Future<bool> Function() applyProfile,
  required Future<void> Function() updateGroups,
}) async {
  try {
    if (!await applyProfile()) {
      return const BackupRestoreOutcome(
        committed: true,
        activationSucceeded: false,
        activationError: 'The proxy core rejected the restored profile',
      );
    }
    await updateGroups();
    return const BackupRestoreOutcome(
      committed: true,
      activationSucceeded: true,
    );
  } catch (_) {
    return const BackupRestoreOutcome(
      committed: true,
      activationSucceeded: false,
      activationError: 'The proxy core could not reload the restored profile',
    );
  }
}

/// Source import needs a usable core, but must not start a VPN session.
Future<T> runProfileSourceWithReadyCore<T>({
  required Future<bool> Function() ensureReady,
  required Future<T> Function() operation,
}) async {
  if (!await ensureReady()) {
    throw StateError('Proxy core initialization failed. Please retry.');
  }
  return operation();
}

Future<bool> ensureRestoreValidationCoreReady({
  required bool isConnected,
  required Future<bool> Function() connectCore,
  required Future<bool> Function() isCoreInitialized,
  required Future<bool> Function() initializeCore,
}) async {
  if (!isConnected && !await connectCore()) return false;
  if (await isCoreInitialized()) return true;
  return initializeCore();
}
