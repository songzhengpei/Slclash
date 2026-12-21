bool validProfileUrl(String value) {
  if (RegExp(r'\s').hasMatch(value)) return false;
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      uri.port > 0 &&
      uri.port <= 65535;
}
