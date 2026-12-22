import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:yaml/yaml.dart' show YamlException;

import 'agent_diagnostics.dart';
import 'agent_override_draft.dart';
import 'agent_override_source.dart';
import 'mcp_protocol.dart';

class _Change {
  const _Change(this.before, this.after, this.kind);
  final OverrideSnapshot before, after;
  final SettingsApplyKind kind;
  _Change reverse() => _Change(after, before, kind);
  _Change bind(String key) => _Change(before.bind(key), after.bind(key), kind);
}

typedef _Proposal = ({_Change change, DateTime expires});

class AgentOverrideTools {
  AgentOverrideTools(this.source, this.timeout, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  final AgentOverrideSource source;
  final Duration timeout;
  final DateTime Function() now;
  final _proposals = <String, _Proposal>{};
  static const ttl = Duration(minutes: 5);
  final _random = Random.secure();
  _Change? _lastApplied;
  Timer? _expiry;
  int _generation = 0;
  bool _busy = false;

  void invalidate() {
    _generation++;
    _proposals.clear();
    _lastApplied = null;
    _expiry?.cancel();
  }

  void _prune() {
    _expiry?.cancel();
    final time = now();
    _proposals.removeWhere((_, p) => !p.expires.isAfter(time));
    if (_proposals.isNotEmpty) {
      _expiry = Timer(_proposals.values.first.expires.difference(time), _prune);
    }
  }

  List<McpTool> get tools => [
    McpTool(
      'preview_config_override',
      'Preview a minimal override without saving. Inspect warnings, diff and applyKind before asking for confirmation.',
      const {
        'scope': {
          'type': 'string',
          'enum': ['profile', 'global'],
          'default': 'profile',
        },
        'setFields': {'type': 'object', 'maxProperties': 50},
        'clearFields': {
          'type': 'array',
          'items': {'type': 'string', 'minLength': 1},
          'maxItems': 50,
          'uniqueItems': true,
        },
        'yamlPatch': {'type': 'string'},
        'resetScope': {'type': 'boolean', 'default': false},
        'includeSecrets': {'type': 'boolean', 'default': false},
      },
      _preview,
    ),
    McpTool(
      'apply_config_override',
      'After user confirmation, submit one preview ID or undo the last confirmed change with rollbackLast.',
      const {
        'proposalId': {'type': 'string', 'minLength': 1},
        'rollbackLast': {'type': 'boolean', 'default': false},
      },
      _apply,
      validArguments: (args) =>
          args.containsKey('proposalId') != args['rollbackLast'],
      readOnly: false,
      destructive: true,
      idempotent: false,
    ),
  ];

  Future<JsonMap> _preview(JsonMap args) async {
    final generation = _generation;
    final clock = Stopwatch()..start();
    var coreValidated = false;
    JsonMap invalid(String message) => {
      'valid': false,
      'coreValidated': coreValidated,
      'error': message,
    };
    try {
      final start = await source.snapshot();
      final before = await source.compose(start);
      final next = draftOverrides(start, before, args);
      if (start.overrides == next) {
        return {
          'valid': true,
          'noChanges': true,
          'coreValidated': false,
          'scope': args['scope'],
        };
      }
      final end = start.after(next);
      final after = await source.compose(end);
      checkProtectedValues(before, after);
      final validation = await source.validate(after.yaml);
      coreValidated = validation != CoreValidation.skipped;
      if (validation == CoreValidation.rejected) {
        return invalid('Core rejected the candidate configuration');
      }
      final kind = estimateOverride(start, before, end, after);
      final input = (before, after, args['includeSecrets'] as bool);
      final diff = before.yaml.length + after.yaml.length > 32000
          ? await compute(overrideDiff, input)
          : overrideDiff(input);
      final audit = auditEffectiveConfig(after);
      if (!start.same(await source.snapshot()) ||
          generation != _generation ||
          clock.elapsed >= timeout) {
        return invalid(staleProposal.message);
      }
      final id = base64UrlEncode(
        List.generate(24, (_) => _random.nextInt(256)),
      );
      _prune();
      if (_proposals.length >= 16) _proposals.remove(_proposals.keys.first);
      _proposals[id] = (
        change: _Change(start, end, kind),
        expires: now().add(ttl),
      );
      _prune();
      return {
        'valid': true,
        'coreValidated': coreValidated,
        'proposalId': id,
        'expiresInSeconds': ttl.inSeconds,
        'scope': args['scope'],
        'applyKind': kind.name,
        'diff': diff,
        'warnings': audit['warnings'],
        'audit': audit,
      };
    } on McpToolFailure catch (e) {
      return invalid(e.message);
    } on YamlException catch (e) {
      final point = e.span?.start;
      return invalid(
        point == null
            ? 'Invalid YAML'
            : 'Invalid YAML at line ${point.line + 1}, column ${point.column + 1}',
      );
    } catch (_) {
      return invalid(
        'Unable to compose or validate overrides. Check field types and profile state.',
      );
    }
  }

  Future<JsonMap> _apply(JsonMap args) async {
    if (_busy) throw const McpToolFailure('settings_busy');
    _prune();
    final rollback = args['rollbackLast'] as bool;
    final proposal = rollback ? null : _proposals.remove(args['proposalId']);
    var change = rollback ? _lastApplied?.reverse() : proposal?.change;
    if (change == null) {
      throw McpToolFailure(
        rollback ? 'nothing_to_rollback' : 'unknown_or_expired_proposal',
      );
    }
    final generation = _generation;
    final clock = Stopwatch()..start();
    bool live() =>
        generation == _generation &&
        clock.elapsed < timeout &&
        (proposal == null || proposal.expires.isAfter(now()));
    _busy = true;
    try {
      if (!change.before.same(await _current()) || !live()) {
        throw staleProposal;
      }
      if (change.before.scopeKey == null &&
          change.after.overrides.profiles.containsKey(change.before.local)) {
        final key = await source.createScope(change.before.id);
        change = change.bind(key);
        if (!change.before.same(await _current()) || !live()) {
          throw staleProposal;
        }
      }
      final outcome = await source.submit(
        change.before,
        change.after.overrides,
        live,
      );
      final success = outcome.phase == 'applied' || outcome.phase == 'deferred';
      if (success && generation == _generation) {
        _lastApplied = rollback ? null : change;
      }
      return {
        'confirmed': success,
        'phase': outcome.phase,
        'applyKind': change.kind.name,
        'canRollback': success && !rollback && generation == _generation,
        if (outcome.phase == 'timeout') ...{
          'unconfirmed': true,
          'mayStillApply': true,
        },
        if (!success) ...{
          'rolledBack': outcome.rolledBack,
          'error': outcome.phase == 'timeout'
              ? '结果尚未确认，改动仍可能稍后生效。请先通过 run_full_checkup 核对状态，不要盲目重试。'
              : outcome.rolledBack
              ? 'Settings failed and were rolled back'
              : 'Settings failed. Recovery not confirmed',
        },
      };
    } finally {
      _busy = false;
    }
  }

  Future<OverrideSnapshot> _current() async {
    try {
      return await source.snapshot();
    } catch (_) {
      // A deleted profile or unreadable owner invalidates the proposal too.
      throw staleProposal;
    }
  }
}
