import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/services/mihomo_config/decoder_key.dart';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'runtime_edits.dart';
import 'runtime_draft.dart';
import 'runtime_document.dart';
import 'runtime_preflight.dart';
import 'structural_config_diff.dart';

enum TrialEffect { changed, unchanged, shadowed, unchecked, conflict, invalid }

class TrialImpact {
  const TrialImpact(
    this.ordinal,
    this.effect, {
    this.field,
    this.updates = 0,
    this.listeners = const [],
    this.lan = false,
    this.independent = false,
    this.dnsListener = false,
    this.controller = false,
  });
  final int ordinal;
  final TrialEffect effect;
  final String? field;
  final int updates;
  final List<Map<String, dynamic>> listeners;
  final bool lan, independent, dnsListener, controller;
  bool get blocked =>
      effect == TrialEffect.invalid || effect == TrialEffect.conflict;

  factory TrialImpact.compare(
    int ordinal,
    RuntimeDocument before,
    RuntimeDocument after, {
    required bool global,
  }) {
    final doc = after.submitted;
    final changes = diffStructuralChanges(before.submitted, doc);
    final withoutLocal = global
        ? putEdits(after.input.store, after.input.scope, {})
        : null;
    final hidden =
        global &&
        changes.isEmpty &&
        editsIn(after.input.store, after.input.scope).isNotEmpty &&
        !deepConfigEquals(
          before.intent(putEdits(before.input.store, before.input.scope, {})),
          after.intent(withoutLocal!),
        );
    final touched = {for (final change in changes) change.path.first};
    // Do not keep names, addresses, credentials or raw YAML for other profiles.
    final listeners = doc['listeners'];
    final dns = valueAt(doc, ['dns', 'listen']);
    return TrialImpact(
      ordinal,
      changes.isNotEmpty
          ? TrialEffect.changed
          : hidden
          ? TrialEffect.shadowed
          : TrialEffect.unchanged,
      updates: changes.length,
      lan:
          doc['allow-lan'] == true &&
          touched.any(
            {
              'allow-lan',
              'bind-address',
              'port',
              'socks-port',
              'redir-port',
              'tproxy-port',
              'ss-config',
              'vmess-config',
              'mixed-port',
              'authentication',
              'skip-auth-prefixes',
              'lan-allowed-ips',
              'lan-disallowed-ips',
            }.contains,
          ),
      independent: touched.any(
        const {
          'tunnels',
          'tuic-server',
          'ss-config',
          'vmess-config',
          'redir-port',
          'tproxy-port',
        }.contains,
      ),
      controller:
          touched.any(
            const {
              'secret',
              'external-controller',
              'external-controller-cors',
              'external-doh-server',
            }.contains,
          ) &&
          (doc['external-controller'] ?? '') != '',
      dnsListener:
          touched.contains('dns') &&
          valueAt(doc, ['dns', 'enable']) == true &&
          dns is String &&
          dns.isNotEmpty,
      listeners:
          listeners is List &&
              touched.any(
                const {
                  'listeners',
                  'authentication',
                  'skip-auth-prefixes',
                  'lan-allowed-ips',
                  'lan-disallowed-ips',
                }.contains,
              )
          ? [
              for (final v in listeners.whereType<Map>())
                if (touched.contains('listeners') ||
                    (_accountListener(v) && listenerOption(v, 'users') == null))
                  {
                    if (_accountListener(v)) 'type': v['type'],
                    'listen': switch (listenerOption(v, 'listen')) {
                      null || '' => '',
                      '0.0.0.0' || '::' || '[::]' || '*' => '*',
                      '[::1]' => '::1',
                      final String addr
                          when InternetAddress.tryParse(addr)?.isLoopback ==
                              true =>
                        '127.0.0.1',
                      _ => 'custom',
                    },
                    if (ifUsers(listenerOption(v, 'users')))
                      'users': const [true]
                    else if (listenerOption(v, 'users') is List)
                      'users': const []
                    else if (listenerOption(v, 'users') != null)
                      'users': false,
                  },
            ]
          : const [],
    );
  }
}

bool _accountListener(Map v) =>
    const {'mixed', 'http', 'socks'}.contains(v['type']);

bool ifUsers(dynamic users) =>
    users is List && users.isNotEmpty || users is Map && users.isNotEmpty;

String policyRevision(SetupState state) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          state.profileId,
          state.overwriteType.name,
          state.profileLastUpdateDate,
          state.script?.id,
          state.rules.map((r) => r.rawValue).toList(),
          state.addedRules.map((r) => r.rawValue).toList(),
          state.proxyGroups.map((g) => g.toJson()).toList(),
        ]),
      ),
    )
    .toString();

bool needsOwnerSelection(RuntimeDraft draft) =>
    draft.global &&
    draft.pending.entries.any(
      (e) =>
          sensitiveOverride(e.key, e.value) &&
          !deepConfigEquals(draft.existing[e.key], e.value),
    );

const lastGlobalReview = 'last-global-review';
String legacyCopyKey(String scope) => 'legacy-copy/$scope';
String _revision(Document value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

/// Only retain the already-saved old delta, never a copy of the subscription.
/// Explicit erasure takes priority. Unbound credentials are never duplicated.
Document checkpointEdits(RuntimeDraft draft, Document proposed, int unchecked) {
  final scope = draft.scope;
  final store = {...proposed};
  if (draft.global && !draft.changesTemplate) {
    if (unchecked == 0) {
      store.remove(lastGlobalReview);
    } else {
      store[lastGlobalReview] = {'unchecked': unchecked};
    }
  }
  final backup = legacyCopyKey(scope);
  if (draft.resetAll || draft.resetKeys.isNotEmpty) {
    store.remove(backup);
    return store;
  }
  if (store.containsKey(backup)) return store;
  final old = editsIn(draft.store, scope);
  final next = editsIn(proposed, scope);
  final legacy = old.entries.any(
    (e) =>
        e.value is Map &&
        e.value['nodes'] is Map &&
        e.value['version'] == null &&
        !deepConfigEquals(e.value, next[e.key]),
  );
  if (legacy && !old.entries.any((e) => sensitiveOverride(e.key, e.value))) {
    store[backup] = {'version': 1, 'edits': old, 'after': _revision(next)};
  }
  return store;
}

/// Rollback to the *protected reader* only. Never hand a v2 edit to v1.
Document? previousEdits(Document store, String scope) {
  final copy = store[legacyCopyKey(scope)];
  if (copy is! Map ||
      copy['version'] != 1 ||
      copy['edits'] is! Map ||
      copy['after'] != _revision(editsIn(store, scope))) {
    return null;
  }
  return putEdits(store, scope, Document.from(copy['edits'] as Map))
    ..remove(legacyCopyKey(scope));
}

class RuntimeTrial {
  const RuntimeTrial({
    required this.sourceTicket,
    required this.store,
    required this.profiles,
    required this.guard,
    required this.impacts,
    required this.fence,
    required this.kind,
    required this.settingsRevision,
    required this.eligible,
    required this.requested,
    required this.scope,
  });
  final int sourceTicket, settingsRevision;
  final Document store, requested;
  final String scope;
  final List<Profile> profiles;
  final SettingsFence? fence;
  final Map<int, ({String scope, String version, String policy})> guard;
  final List<TrialImpact> impacts;
  final SettingsApplyKind kind;
  final Map<int, String> eligible;
  bool get blocked => impacts.any((e) => e.blocked);
  List<int> get skipped => [
    for (final row in impacts)
      if (row.effect == TrialEffect.unchecked) row.ordinal,
  ];

  void verify(
    RuntimeDraft draft,
    Config live,
    List<Profile> current,
    int revision,
  ) {
    if (blocked ||
        scope != draft.scope ||
        revision != settingsRevision ||
        !deepConfigEquals(profiles, current) ||
        draft.settings.currentProfileId != live.currentProfileId ||
        !deepConfigEquals(
          runtimeSettings(live),
          runtimeSettings(draft.settings),
        ) ||
        !deepConfigEquals(requested, draft.proposed)) {
      throw StaleDraft();
    }
  }
}
