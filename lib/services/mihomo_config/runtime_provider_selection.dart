import 'decoder_key.dart';

enum ProviderSelection { candidate, excluded, uncertain }

// NewProxiesParser uses regexp2 (including backtick-separated passes).
// Do not emulate it with Dart RegExp. Type exclusions precede both name
// matching and duplicate removal. Provider keys do not fold underscores.
class ProviderSelectionCheck {
  ProviderSelectionCheck(Map source) {
    for (final key in ['exclude-type', 'filter', 'exclude-filter']) {
      final match = decoderKey(source, key, replaceUnderscores: false);
      final value = source[match.key];
      if (match.ambiguous || value != null && value is! String) {
        _uncertain = true;
      } else if (value is String && value.isNotEmpty) {
        if (key == 'exclude-type') {
          _excluded.addAll(value.toLowerCase().replaceAll('ſ', 's').split('|'));
        } else {
          _uncertain = true;
        }
      }
    }
  }

  final _excluded = <String>{};
  final _seen = <String>{};
  bool _uncertain = false;

  ProviderSelection next(Map row) {
    final type = row['type'];
    if (type is String && _excluded.contains(type.toLowerCase())) {
      return ProviderSelection.excluded;
    }
    final name = row['name'];
    if (_uncertain) return ProviderSelection.uncertain;
    if (name is String && !_seen.add(name)) return ProviderSelection.excluded;
    return ProviderSelection.candidate;
  }
}

ProviderSelection providerSelectionAt(Map source, int index, Map row) {
  final check = ProviderSelectionCheck(source);
  final payload = source['payload'];
  if (payload is List) {
    for (final item in payload.take(index).whereType<Map>()) {
      check.next(item);
    }
  }
  return check.next(row);
}
