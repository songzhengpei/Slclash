part of '../action.dart';

// Weak, identity-based tokens. Replacing an object breaks the diagnostic
// sequence rather than joining different sources with matching labels.
final _sourceTokens = Expando<Object>();
Object? _sourceToken(Object source) {
  if (!BetaDiagnostics.available) return null;
  return _sourceTokens[source] ??= Object();
}

DiagnosticEvent configFailureStage(String? stage) => switch (stage) {
  'input' => DiagnosticEvent.configInput,
  'parse' => DiagnosticEvent.configParse,
  'dependencies' => DiagnosticEvent.configDependencies,
  'listeners' => DiagnosticEvent.configListeners,
  _ => DiagnosticEvent.configCommit,
};

/// A provider's existing groups may still be ready after a failed refresh.
/// Keep this command's receipt independent of readiness and UI refresh.
DiagnosticEvent? providerWriteOutcome(
  String? message, {
  required bool importing,
  required String stale,
}) {
  if (message == null || message == stale) return null;
  if (message == CoreCommandOutcome.unconfirmed || message == providerFileUnconfirmed) {
    return importing
        ? DiagnosticEvent.providerImportUnknown
        : DiagnosticEvent.providerRefreshUnknown;
  }
  if (message.isEmpty) {
    return importing
        ? DiagnosticEvent.providerImported
        : DiagnosticEvent.providerRefreshed;
  }
  return importing
      ? DiagnosticEvent.providerImportFailed
      : DiagnosticEvent.providerRefreshFailed;
}

@visibleForTesting
DiagnosticEvent appliedConfigDiagnostic({
  required bool recovered,
  required bool degraded,
}) {
  // A replay may itself have fallen back to a temporary empty configuration.
  if (degraded) return DiagnosticEvent.configDegraded;
  return recovered
      ? DiagnosticEvent.configFallback
      : DiagnosticEvent.configApplied;
}
