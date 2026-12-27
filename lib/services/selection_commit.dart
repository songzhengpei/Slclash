import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fl_clash/plugins/service.dart';

/// Capture this before debouncing. Re-reading at dispatch must never adopt a
/// different session or a replacement configuration with the same group names.
class SelectionAttempt {
  SelectionAttempt({
    required this.profileId,
    required this.group,
    required this.choice,
    this.restoreDefault = false,
    required this.fence,
    required this.owner,
  }) : seq = _nextSeq(),
       id = _id();

  static int _last = 0;
  static int _nextSeq() =>
      _last = max(_last + 1, DateTime.now().microsecondsSinceEpoch);

  static String _id() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  final int profileId;
  final String group;
  final String choice;
  final bool restoreDefault;
  final Future<SettingsFence?>? fence;
  final Future<String?> owner;
  final int seq;
  final String id;

  String get data => jsonEncode({
    'id': id,
    'seq': seq,
    'group': group,
    'choice': choice,
    if (restoreDefault) 'restoreDefault': true,
  });
}

enum SelectionState { selected, rejected, unconfirmed, expired }

typedef SelectionOutcome = ({SelectionState state, String message});

/// Called inside the config lease, including the read-only reconciliation.
/// A late successful B still becomes the durable baseline when C is queued.
/// No status read can dispatch the mutation again (especially unfix).
Future<SelectionOutcome> submitSelection({
  required SelectionAttempt attempt,
  required Service channel,
  required bool Function() current,
  required bool Function() latest,
  required Future<void> Function(String owner, String choice) confirmed,
  required void Function(String choice) runtimeConfirmed,
  required void Function(String choice) unmirrored,
  bool Function()? canRetryOnFenceBump,
}) async {
  const expired = (state: SelectionState.expired, message: '');
  const unknown = (state: SelectionState.unconfirmed, message: '');
  final expected = await (attempt.fence ?? channel.freshSettingsFence());
  final owner = await attempt.owner;
  if (expected == null || owner == null) return unknown;

  Future<void> mirror(String choice) async {
    try {
      await confirmed(owner, choice);
    } catch (_) {
      // A local database failure cannot undo a native confirmation.
      if (current()) unmirrored(choice);
    }
  }

  Future<void> reconcileBaseline(SettingsFence expectedFence) async {
    // B can have committed even when both Binder receipts were lost.
    // Read at most once, never reissue B and never claim a receipt for it.
    try {
      final choices = await readConfirmedSelections(
        channel: channel,
        profileId: attempt.profileId,
        owner: owner,
        expected: expectedFence,
        runtimeConfirmed: (runtime) {
          final choice = runtime[attempt.group];
          if (current() && choice != null) runtimeConfirmed(choice);
        },
      );
      final choice = choices?[attempt.group];
      if (current() && choice != null) await mirror(choice);
    } catch (_) {
      // No matching snapshot. Keep the last known confirmed baseline.
    }
  }

  Future<SelectionOutcome> submitOnce(
    SelectionAttempt op,
    SettingsFence expectedFence,
  ) async {
    if (!current() || !latest()) return expired;
    final fresh = await channel.freshSettingsFence();
    if (!current() || !latest()) return expired;
    if (fresh == null) return unknown;
    if (fresh != expectedFence) return expired;

    final data = op.data;
    for (final operation in const ['selection', 'selectionStatus']) {
      if (!current()) return expired;
      SettingsWriteResult result;
      try {
        result = await channel
            .conditionalSettingsWrite(
              expectedFence,
              operation,
              data,
              profileId: op.profileId,
              profileOwner: owner,
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        continue;
      }
      if (!current()) return expired;
      if (result.fence != null && result.fence != expectedFence) return expired;
      if (result.fence == null || result.operationId != op.id) continue;
      // A Binder reply may have waited behind a stop or a session restart.
      final after = await channel.freshSettingsFence();
      if (!current()) return expired;
      if (after == null) continue;
      if (after != expectedFence) return expired;
      if (result.stage == 'rejected' && result.message.isNotEmpty) {
        await reconcileBaseline(expectedFence);
        if (!current()) return expired;
        return (state: SelectionState.rejected, message: result.message);
      }
      if (result.stage == 'selected' &&
          result.message.isEmpty &&
          result.selection == op.choice) {
        // A degraded document can be live while a different, complete
        // document remains the recovery point for this very same owner.
        if (result.degraded) {
          runtimeConfirmed(op.choice);
        } else {
          await mirror(op.choice);
        }
        return (state: SelectionState.selected, message: '');
      }
    }
    await reconcileBaseline(expectedFence);
    return current() ? unknown : expired;
  }

  final first = await submitOnce(attempt, expected);
  if (first.state == SelectionState.expired &&
      canRetryOnFenceBump != null &&
      current() &&
      latest() &&
      canRetryOnFenceBump()) {
    final fresh = await channel.freshSettingsFence();
    if (!current() || !latest()) return expired;
    if (fresh == null) return unknown;
    if (fresh.sessionId == expected.sessionId &&
        fresh.state == expected.state &&
        fresh.epoch == expected.epoch &&
        fresh.configRevision != expected.configRevision) {
      final retryAttempt = SelectionAttempt(
        profileId: attempt.profileId,
        group: attempt.group,
        choice: attempt.choice,
        restoreDefault: attempt.restoreDefault,
        fence: Future.value(fresh),
        owner: Future.value(owner),
      );
      return submitOnce(retryAttempt, fresh);
    }
  }
  return first;
}

Future<Map<String, String>?> readConfirmedSelections({
  required Service channel,
  required int profileId,
  required String owner,
  required SettingsFence expected,
  required void Function(Map<String, String>) runtimeConfirmed,
}) async {
  final result = await channel
      .conditionalSettingsWrite(
        expected,
        'selectionSnapshot',
        '{}',
        profileId: profileId,
        profileOwner: owner,
      )
      .timeout(const Duration(seconds: 4));
  if (result.fence != expected ||
      result.stage != 'selected' ||
      result.message.isNotEmpty ||
      result.selection == null ||
      await channel.freshSettingsFence() != expected) {
    return null;
  }
  try {
    final value = jsonDecode(result.selection!);
    if (value is! Map<String, dynamic> ||
        value.values.any((choice) => choice is! String)) {
      return null;
    }
    final floor = result.sequenceFloor;
    if (floor != null && floor > 0 && floor < 0x7fffffffffffffff) {
      SelectionAttempt._last = max(SelectionAttempt._last, floor);
    }
    final choices = value.cast<String, String>();
    if (result.degraded) {
      runtimeConfirmed(choices);
      return const {};
    }
    return choices;
  } on FormatException {
    return null;
  }
}
