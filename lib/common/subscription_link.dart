/// Keep the original HTTP URL byte-for-byte, including signed query strings.
/// Only decode the outer install-config envelope.
final class SubscriptionLink {
  const SubscriptionLink._(this.url, this.name);

  final String url;
  final String? name;

  static SubscriptionLink? parse(String? raw) {
    final value = raw?.trim();
    if (value == null || value.isEmpty) return null;
    try {
      final uri = Uri.tryParse(value);
      if (uri == null) return null;
      if (const {'clash', 'clashmeta', 'flclash'}.contains(uri.scheme)) {
        if (uri.host != 'install-config' ||
            uri.userInfo.isNotEmpty ||
            uri.hasPort ||
            (uri.path.isNotEmpty && uri.path != '/')) {
          return null;
        }
        final params = uri.queryParametersAll;
        final urls = params['url'];
        if (urls == null || urls.length != 1) return null;
        return _http(urls.single.trim(), params['name']?.firstOrNull?.trim());
      }
      return _http(value, null);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static SubscriptionLink? _http(String url, String? label) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        url.contains(RegExp(r'[\s\\\x00-\x1f\x7f]')) ||
        uri.port < 1 ||
        uri.port > 65535) {
      return null;
    }
    final name = label?.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    return SubscriptionLink._(url, name == null || name.isEmpty ? null : name);
  }
}
