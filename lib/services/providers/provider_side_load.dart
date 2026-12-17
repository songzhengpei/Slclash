import 'dart:convert';
import 'dart:io';

const providerFileUnconfirmed =
    'Provider accepted but file contents not confirmed';

/// Only Mihomo may write the destination, after parsing the submitted text.
/// A stale operation returns null. Only an empty message confirms success.
Future<String?> importProviderText({
  required String? path,
  required List<int> bytes,
  required bool Function() isCurrent,
  required Future<String> Function(String data) submit,
  required Future<void> Function() refresh,
}) async {
  if (!isCurrent()) return null;
  if (path == null || path.isEmpty) return 'Provider path is unavailable';
  if (bytes.isEmpty) return 'Provider file is empty';

  // Dart's decoder silently removes a leading UTF-8 BOM. This bridge can
  // transfer text only, so reject it rather than submitting different bytes.
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    return 'Provider import requires UTF-8 without a BOM';
  }
  final String data;
  try {
    data = utf8.decode(bytes);
  } on FormatException {
    return 'Provider import requires UTF-8 text';
  }

  final message = await submit(data);
  if (!isCurrent()) return null;
  if (message.isNotEmpty) return message;

  // A matching in-memory hash can make Mihomo skip writing a missing or
  // damaged file. Never try to repair it here, as the target may have changed.
  final persisted = await _matchesFile(path, bytes);
  if (!isCurrent()) return null;
  await refresh();
  if (!isCurrent()) return null;
  return persisted ? '' : providerFileUnconfirmed;
}

Future<bool> _matchesFile(String path, List<int> bytes) async {
  var offset = 0;
  try {
    await for (final chunk in File(path).openRead()) {
      if (offset + chunk.length > bytes.length) return false;
      for (final byte in chunk) {
        if (byte != bytes[offset++]) return false;
      }
    }
    return offset == bytes.length;
  } on FileSystemException {
    return false;
  }
}
