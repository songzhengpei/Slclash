import 'package:flutter/foundation.dart';
import '../mihomo_config/runtime_document.dart';
import 'package:fl_clash/models/models.dart';

/// Last acknowledged materialization, not merely the current preferences.
class SettingsRuntimeRecord {
  const SettingsRuntimeRecord(
    this.config,
    this.yaml, {
    this.savedEditRevision = 0,
    this.configRevision,
    this.profileOwner,
    this.document,
  });
  final int savedEditRevision;
  final String? configRevision;
  final String? profileOwner;
  final Config config;
  final RuntimeDocument? document;
  Config get effective => document == null
      ? config
      : config.copyWith(
          patchClashConfig: projectPatch(
            document!.submitted,
            config.patchClashConfig,
          ),
        );
  final String yaml;
}

int settingsSavedEditRevision = 0;

final settingsRuntimeRecord = ValueNotifier<SettingsRuntimeRecord?>(null);

class SettingsApplyCancelled implements Exception {
  const SettingsApplyCancelled();
}

class SettingsPartiallyApplied implements Exception {
  const SettingsPartiallyApplied();
}

class SettingsApplyFailure implements Exception {
  const SettingsApplyFailure(
    this.cause, {
    this.restoreError,
    this.previousConfirmed = false,
  });
  final bool previousConfirmed;
  final Object cause;
  final Object? restoreError;
  @override
  String toString() =>
      restoreError == null ? '$cause' : '$cause; restore failed: $restoreError';
}
