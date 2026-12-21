/// Match the pinned structure.Decoder without rewriting subscription keys.
/// Exact spelling wins. For multiple non-exact matches Go map iteration is
/// unordered, so no individual alias can serve as evidence of the value.
({String? key, bool ambiguous}) decoderKey(
  Map row,
  String field, {
  bool replaceUnderscores = true,
}) {
  if (row.containsKey(field)) return (key: field, ambiguous: false);
  String normalize(String name) {
    final folded = name.toLowerCase().replaceAll('ſ', 's');
    return replaceUnderscores ? folded.replaceAll('_', '-') : folded;
  }

  final wanted = normalize(field);
  String? found;
  for (final name in row.keys.whereType<String>()) {
    if (normalize(name) != wanted) continue;
    if (found != null) return (key: null, ambiguous: true);
    found = name;
  }
  return (key: found, ambiguous: false);
}

/// Only for listener users and listen, where false is not a valid setting.
/// Ambiguity is displayed as unverified and never as inherited authentication.
dynamic listenerOption(Map row, String field) {
  final match = decoderKey(row, field);
  if (match.ambiguous) return false;
  return match.key == null ? null : row[match.key];
}
