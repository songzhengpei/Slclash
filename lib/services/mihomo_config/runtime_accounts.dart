import 'dart:convert';

import 'decoder_key.dart';
import 'runtime_provider_selection.dart';
import 'runtime_tuic.dart';

const optionalTlsAccounts = {'http', 'socks5', 'gost-relay'};
const outboundAccountTypes = {...optionalTlsAccounts, 'ssh', 'trusttunnel'};
const accountTlsFields = {
  'sni',
  'certificate',
  'private-key',
  'skip-cert-verify',
  'name-cert-verify',
  'fingerprint',
  'client-fingerprint',
};

/// Return only a known schema key. Ambiguous spellings cannot establish
/// which value would be used by the core.
String? ambiguousAccountKey(Map row, {bool outbound = true}) {
  final type = row['type'];
  final keys = type == 'tuic'
      ? (outbound
            ? const ['token', 'uuid', 'password']
            : const ['token', 'users'])
      : outbound && outboundAccountTypes.contains(type)
      ? [
          'username',
          'password',
          if (type == 'http') 'headers',
          if (type == 'ssh') ...[
            'private-key',
            'private-key-passphrase',
            'host-key',
          ] else ...[
            if (optionalTlsAccounts.contains(type)) 'tls',
            ...accountTlsFields,
          ],
          if (type == 'trusttunnel') ...['quic', 'alpn'],
        ]
      : const <String>[];
  for (final key in keys) {
    if (decoderKey(row, key).ambiguous) return key;
  }
  return null;
}

/// Both the editor and materialized drafts (including YAML and global edits)
/// check the actual wire constraints, without constructing any clients.
String? outboundAccountIssue(Map row) {
  final type = row['type'];
  if (!outboundAccountTypes.contains(type)) return null;
  final ambiguous = ambiguousAccountKey(row);
  if (ambiguous != null) return ambiguous;
  dynamic get(String key) => row[decoderKey(row, key).key];
  bool present(dynamic v) => v != null && v.toString().isNotEmpty;
  bool enabled(dynamic v) => v == true || v is int && v != 0;
  if (type == 'http') {
    // The HTTP adapter serializes CONNECT fields directly. Validate both
    // sides even when a whole row came from YAML or a global override.
    final headers = get('headers');
    bool hasBreak(Object? value) =>
        value is String && (value.contains('\r') || value.contains('\n'));
    if (headers is Map &&
        headers.entries.any((e) => hasBreak(e.key) || hasBreak(e.value))) {
      return 'headers';
    }
  }
  if (type == 'gost-relay' || type == 'socks5' && present(get('username'))) {
    for (final key in ['username', 'password']) {
      final value = get(key);
      if (value != null && utf8.encode(value.toString()).length > 255) {
        return key;
      }
    }
  }
  if (type == 'trusttunnel') {
    final alpn = get('alpn');
    final expected = enabled(get('quic')) ? 'h3' : 'h2';
    if (alpn != null &&
        (alpn is! List || alpn.isNotEmpty && !alpn.contains(expected))) {
      return 'alpn';
    }
  }
  if (type == 'trusttunnel' ||
      optionalTlsAccounts.contains(type) && enabled(get('tls'))) {
    if (present(get('certificate')) != present(get('private-key'))) {
      return 'certificate / private-key';
    }
  }

  return null;
}

/// Check only materialized rows. Remote payloads must never be fetched during
/// preview. Use an ordinal, never a provider or account name, in diagnostics.
String? authenticationIssue(Map doc) {
  String? rows(
    dynamic values,
    String section, {
    bool listener = false,
    Map? provider,
  }) {
    final selection = provider == null
        ? null
        : ProviderSelectionCheck(provider);
    if (values is! List) return null;
    for (final (index, row) in values.indexed) {
      if (row is! Map) continue;
      // Keep credential checks for possible matches, including regex filters.
      if (selection?.next(row) == ProviderSelection.excluded) continue;
      final key = row['type'] == 'tuic'
          ? tuicAuthIssue(row, listener: listener)
          : listener
          ? null
          : outboundAccountIssue(row);
      if (key != null) return '$section[$index].$key';
    }
    return null;
  }

  final direct =
      rows(doc['proxies'], 'proxies') ??
      rows(doc['listeners'], 'listeners', listener: true);
  if (direct != null) return direct;
  final legacy = doc['tuic-server'];
  if (legacy is Map && legacy['enable'] == true) {
    final key = tuicAuthIssue(legacy, listener: true);
    if (key != null) return 'tuic-server.$key';
  }
  final providers = doc['proxy-providers'];
  if (providers is Map) {
    for (final (i, source) in providers.values.indexed) {
      if (source is! Map) continue;
      final issue = rows(
        source['payload'],
        'proxy-providers[$i].payload',
        provider: source,
      );
      if (issue != null) return issue;
    }
  }
  return null;
}
