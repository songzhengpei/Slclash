part of 'media_check_data.dart';

enum MediaReplyKind { success, failure, unavailable, invalid }

typedef MediaCheckReply = ({MediaReplyKind kind, MediaCheckResult? result});

/// Only an actual probe may change node history. Decode the wire shape before
/// the tolerant cache reader can fill in missing fields with failure defaults.
MediaCheckReply classifyMediaCheckReply(String raw, String name, String mode) {
  const invalid = (kind: MediaReplyKind.invalid, result: null);
  if (raw.isEmpty || name.isEmpty) return invalid;
  try {
    final data = json.decode(raw) as Map<String, dynamic>;
    if (data['name'] != name) return invalid;
    if (data['error'] != null) {
      return (kind: MediaReplyKind.unavailable, result: null);
    }
    final at = data['checked-at'];
    if (at is! int || at <= 0 || at > 8640000000000000) return invalid;
    final https = data['https'] as Map<String, dynamic>;
    final gpt = (data['chatgpt'] as Map<String, dynamic>)['status'];
    final youtube = (data['youtube'] as Map<String, dynamic>)['status'];
    final bool success;
    if (mode == 'health') {
      if (gpt != 'skipped' || youtube != 'skipped') return invalid;
      // checkHTTPS emits a sorted list even when every probe failed. A
      // missing list means the checks did not run.
      final values = https['values'] as List;
      if (https['total'] != 3 ||
          https['success'] != values.length ||
          values.length > 3 ||
          https['delay'] !=
              (values.isEmpty ? -1 : values[values.length ~/ 2])) {
        return invalid;
      }
      var previous = 0;
      for (final value in values) {
        if (value is! int || value <= 0 || value > 65535 || value < previous) {
          return invalid;
        }
        previous = value;
      }
      success = values.isNotEmpty;
    } else {
      if (https['total'] != 0 ||
          https['success'] != 0 ||
          https['delay'] != -1 ||
          (https['values'] as List?)?.isNotEmpty == true) {
        return invalid;
      }
      if (mode == 'gpt' && youtube == 'skipped') {
        if (!const {
          'clean',
          'unsupported',
          'failed',
          'timeout',
        }.contains(gpt)) {
          return invalid;
        }
        success = gpt == 'clean';
      } else if (mode == 'youtube' && gpt == 'skipped') {
        if (!const {
          'available',
          'cn_confirmed',
          'unavailable',
          'unknown',
          'failed',
          'timeout',
        }.contains(youtube)) {
          return invalid;
        }
        success = youtube == 'available';
      } else {
        return invalid;
      }
    }
    return (
      kind: success ? MediaReplyKind.success : MediaReplyKind.failure,
      result: MediaCheckResult.fromJson(data),
    );
  } on FormatException {
    return invalid;
  } on TypeError {
    return invalid;
  }
}
