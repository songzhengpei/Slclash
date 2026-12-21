import 'decoder_key.dart';

// Match the pinned gofrs/uuid.Parse forms. TUIC uses FromStringOrNil, so
// invalid inputs otherwise share a single key in the listener's user map.
String? _tuicId(Object? value) {
  if (value is! String) return null;
  var id = value;
  if (id.startsWith('urn:uuid:')) {
    id = id.substring(9);
  } else if (id.startsWith('{') && id.endsWith('}')) {
    id = id.substring(1, id.length - 1);
  }
  if (!RegExp(
    r'^(?:[a-fA-F0-9]{32}|[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12})$',
  ).hasMatch(id)) {
    return null;
  }
  return id.replaceAll('-', '').toLowerCase();
}

/// Return only a fixed key. Never expose the offending UUID, token or password.
/// The editor asks for one outbound method. Existing YAML can supply both,
/// with a nonempty v4 token taking precedence in the core.
String? tuicAuthIssue(Map row, {required bool listener, bool editing = false}) {
  final fields = <String, dynamic>{};
  for (final name in [
    'token',
    if (listener) 'users' else ...['uuid', 'password'],
  ]) {
    final match = decoderKey(row, name);
    if (match.ambiguous) return name;
    if (match.key != null) fields[name] = row[match.key];
  }
  final token = fields['token'];
  if (listener) {
    if (token != null &&
        (token is! List ||
            token.any((v) => v == null || v.toString().isEmpty))) {
      return 'token';
    }
    final users = fields['users'];
    if (users == null) return null;
    if (users is! Map) return 'users';
    final seen = <String>{};
    for (final user in users.entries) {
      final id = _tuicId(user.key);
      if (id == null ||
          !seen.add(id) ||
          user.value == null ||
          user.value.toString().isEmpty) {
        return 'users';
      }
    }
    return null;
  }
  bool present(String key) => fields[key]?.toString().isNotEmpty == true;
  if (present('token')) {
    if (editing && (present('uuid') || present('password'))) {
      return 'token / uuid';
    }
    return null;
  }
  if (editing && (!present('uuid') || !present('password'))) {
    return 'token / uuid + password';
  }
  return _tuicId(fields['uuid']) == null ? 'uuid' : null;
}

/// Check only materialized rows. Remote payloads must never be fetched during
/// preview. Use an ordinal, never a provider or account name, in diagnostics.
String? tuicDocumentIssue(Map doc) {
  String? rows(dynamic values, String section, {bool listener = false}) {
    if (values is! List) return null;
    for (final (index, row) in values.indexed) {
      if (row is! Map || row['type'] != 'tuic') continue;
      final key = tuicAuthIssue(row, listener: listener);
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
      final issue = rows(source['payload'], 'proxy-providers[$i].payload');
      if (issue != null) return issue;
    }
  }
  return null;
}
