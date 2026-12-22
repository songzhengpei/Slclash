import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'settings_contract.dart';
import 'settings_runtime.dart';
import '../mihomo_config/structural_config_diff.dart';

enum SettingsApplyPhase { idle, pending, applying, applied, deferred, failed }

enum SettingsEditScope { currentProfile, allProfiles, device }

class SettingsApplyStatus {
  const SettingsApplyStatus(
    this.phase, {
    this.reconnect = false,
    this.error,
    this.scope,
    this.revision = 0,
  });
  final SettingsApplyPhase phase;
  final bool reconnect;
  final String? error;
  final SettingsEditScope? scope;
  final int revision;
}

SettingsEditScope? _scopeOf(List<StructuralChange> changes) {
  final scopes = {
    for (final change in changes)
      switch (change.path) {
        ['configOverrides', 'profiles', ...] =>
          SettingsEditScope.currentProfile,
        ['configOverrides', 'global', ...] => SettingsEditScope.allProfiles,
        ['vpn', ...] ||
        ['patch', 'tun', ...] ||
        [
          'appendSystemDns' || 'routeMode' || 'bypassDomain',
        ] => SettingsEditScope.device,
        _ => null,
      },
  };
  return scopes.length == 1 ? scopes.single : null;
}

/// One queue for settings, with a frozen attempt and conditional rollback.
/// The transport owns runtime rollback; this queue owns preference rollback.
class SettingsApplyQueue {
  SettingsApplyQueue({
    required Config baseline,
    required this.read,
    required this.canApply,
    required this.apply,
    required this.restorePreferences,
    required this.onStatus,
  }) : _baseline = baseline;

  final Config Function() read;
  final bool Function() canApply;
  final Future<void> Function(Config, SettingsApplyKind, bool Function()) apply;
  final Future<void> Function(Config) restorePreferences;
  final void Function(SettingsApplyStatus) onStatus;
  Config _baseline;
  Config? _pendingAcknowledgement;
  int? _pendingSavedRevision;
  Timer? _timer;
  int _revision = 0;
  int? _deferredRevision;
  SettingsEditScope? _lastScope;
  DiagnosticScope? _editScope;
  int _context = 0;
  bool _busy = false;
  bool _disposed = false;
  bool _restoring = false;
  bool _forceRecovery = false;
  final List<StructuralChange> _editsDuringAttempt = [];
  final Map<int, Future<void> Function()> _savedEdits = {};
  bool get busy => _busy;

  SettingsApplyKind _kind(Config config) {
    final kind = settingsApplyKind(_baseline, config);
    if (kind == SettingsApplyKind.vpn) return kind;
    return _forceRecovery || _savedEdits.isNotEmpty
        ? SettingsApplyKind.reload
        : kind;
  }

  /// Called only after an editor has committed its draft to storage.
  void savedEdit(Future<void> Function() rollback) {
    if (_disposed) return;
    _savedEdits[++settingsSavedEditRevision] = rollback;
    _revision++;
    _lastScope = null;
    _editScope = BetaDiagnostics.scope();
    _schedule();
  }

  void _invalidateContext() {
    _context++;
    _pendingAcknowledgement = null;
    _pendingSavedRevision = null;
    _timer?.cancel();
  }

  void acknowledged(Config config, {int? savedRevision}) {
    if (_disposed || config.currentProfileId != read().currentProfileId) return;
    if (_busy) {
      _pendingAcknowledgement = config;
      _pendingSavedRevision = savedRevision;
      return;
    }
    _baseline = config;
    if (savedRevision != null) {
      _savedEdits.removeWhere((revision, _) => revision <= savedRevision);
    }
    if (_kind(read()) == SettingsApplyKind.none) {
      _timer?.cancel();
      onStatus(const SettingsApplyStatus(SettingsApplyPhase.idle));
    } else {
      _schedule();
    }
  }

  void change(Config previous, Config next) {
    if (_disposed) return;
    if (previous.currentProfileId != next.currentProfileId) {
      _invalidateContext();
      _forceRecovery = false;
      _revision++;
      _lastScope = null;
      _editScope = null;
      _baseline = _baseline.copyWith(currentProfileId: next.currentProfileId);
      _savedEdits.clear();
      // CoreManager owns immediate profile application and its feedback.
      // Changing subscription is not a deferred settings edit.
      onStatus(const SettingsApplyStatus(SettingsApplyPhase.idle));
      return;
    }
    if (_restoring) return;
    final changes = diffStructuralChanges(
      runtimeSettings(previous),
      runtimeSettings(next),
    );
    if (changes.isEmpty) return;
    if (_busy) _editsDuringAttempt.addAll(changes);
    _lastScope = _scopeOf(changes);
    _revision++;
    _editScope = BetaDiagnostics.scope();
    _schedule();
  }

  void _publish(SettingsApplyPhase phase, {bool reconnect = false}) {
    onStatus(
      SettingsApplyStatus(
        phase,
        reconnect: reconnect,
        scope: _lastScope,
        revision: _revision,
      ),
    );
  }

  // Rebinding and replaying the same saved edit can publish deferred
  // several times. A profile switch alone never represents an edit.
  void _deferred() {
    if (_deferredRevision != _revision) {
      _deferredRevision = _revision;
      _editScope?.record(DiagnosticEvent.settingsDeferred);
    }
    _publish(SettingsApplyPhase.deferred);
  }

  void sessionChanged() {
    if (!canApply()) {
      _invalidateContext();
      if (_kind(read()) != SettingsApplyKind.none) {
        _deferred();
      }
    } else if (!_busy && _kind(read()) != SettingsApplyKind.none) {
      _schedule();
    }
    // An explicit start/resume applies the saved configuration itself.
  }

  void retry() {
    _forceRecovery = true;
    _revision++;
    _lastScope = null;
    _editScope = BetaDiagnostics.scope();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!canApply()) {
      _deferred();
      return;
    }
    final kind = _kind(read());
    // Reverting a pending edit still deserves feedback, without a reload.
    if (kind == SettingsApplyKind.none) {
      if (!_busy) _publish(SettingsApplyPhase.applied);
      return;
    }
    _publish(
      SettingsApplyPhase.pending,
      reconnect: kind == SettingsApplyKind.vpn,
    );
    _timer = Timer(
      kind == SettingsApplyKind.hot && !_busy
          ? Duration.zero
          : const Duration(seconds: 1),
      _drain,
    );
  }

  Future<void> _drain() async {
    if (_disposed || _busy || !canApply()) return;
    final attempt = read();
    final before = _baseline;
    final kind = _kind(attempt);
    if (kind == SettingsApplyKind.none) return;
    final revision = _revision;
    final context = _context;
    final savedEdits = Map<int, Future<void> Function()>.of(_savedEdits);
    bool valid() =>
        !_disposed &&
        context == _context &&
        attempt.currentProfileId == read().currentProfileId;
    _busy = true;
    _editsDuringAttempt.clear();
    _publish(
      SettingsApplyPhase.applying,
      reconnect: kind == SettingsApplyKind.vpn,
    );
    final operation = (_editScope ?? BetaDiagnostics.scope()).begin(
      DiagnosticOperation.settings,
    );
    final watch = Stopwatch()..start();
    DiagnosticEvent? result;
    try {
      await apply(
        attempt,
        kind,
        () => valid() && revision == _revision && canApply(),
      );
      if (valid()) {
        result = DiagnosticEvent.settingsApplied;
        _savedEdits.removeWhere(
          (revision, _) => savedEdits.containsKey(revision),
        );
        _baseline = attempt;
        _forceRecovery = false;
        if (revision == _revision) {
          _publish(SettingsApplyPhase.applied);
        }
      }
    } on SettingsApplyCancelled {
      if (valid()) {
        if (_deferredRevision != revision) {
          result = DiagnosticEvent.settingsDeferred;
          if (_revision == revision) _deferredRevision = revision;
        }
        if (_revision == revision) _publish(SettingsApplyPhase.deferred);
      }
    } catch (error) {
      if (valid()) {
        result = switch (error) {
          SettingsApplyFailure(restoreError: != null) =>
            DiagnosticEvent.settingsRollbackFailed,
          SettingsApplyFailure(previousConfirmed: true) =>
            DiagnosticEvent.settingsRolledBack,
          _ => DiagnosticEvent.settingsRejected,
        };
        // The runtime may have re-acknowledged A as part of compensating B.
        // That does not acknowledge the preference rollback below. Replaying
        // it in finally would overwrite a persistence failure with idle.
        if (_pendingAcknowledgement == before) {
          _pendingAcknowledgement = null;
          _pendingSavedRevision = null;
        }
        if (error is SettingsApplyFailure && error.restoreError != null) {
          _forceRecovery = true;
        }
        try {
          for (final rollback in savedEdits.values.toList().reversed) {
            await rollback();
            if (!valid()) return;
          }
          _savedEdits.removeWhere(
            (revision, _) => savedEdits.containsKey(revision),
          );
          _restoring = true;
          final persistence = restorePreferences(
            rollbackSettings(
              before,
              attempt,
              read(),
              newerChanges: _editsDuringAttempt,
            ),
          );
          _restoring = false;
          await persistence;
          if (!valid()) return;
        } catch (restoreError) {
          if (!valid()) return;
          operation.record(DiagnosticEvent.preferenceRestoreFailed);
          onStatus(
            SettingsApplyStatus(
              SettingsApplyPhase.failed,
              error: '$error; preference restore failed: $restoreError',
            ),
          );
          return;
        } finally {
          _restoring = false;
        }
        onStatus(
          SettingsApplyStatus(SettingsApplyPhase.failed, error: '$error'),
        );
      }
    } finally {
      if (result == null || _disposed || context != _context) {
        operation.cancel();
      } else {
        operation.finish(result, durationMs: watch.elapsedMilliseconds);
      }
      _busy = false;
      final acknowledgement = _pendingAcknowledgement;
      final savedRevision = _pendingSavedRevision;
      _pendingAcknowledgement = null;
      _pendingSavedRevision = null;
      if (acknowledgement != null) {
        acknowledged(acknowledgement, savedRevision: savedRevision);
      }
      if (!_disposed && valid() && revision != _revision && canApply()) {
        _schedule();
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
