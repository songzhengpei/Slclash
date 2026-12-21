import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Android's Binder buffer is shared by all in-flight calls. Keep each
/// encoded message below 65 KiB, including when the source is not ASCII.
Future<T> withRuntimeBuffer<T>(
  List<int> source, {
  required Future<String> Function(String) send,
  required Future<T> Function(String) consume,
}) async {
  if (source.isEmpty || source.length > 64 * 1024 * 1024) {
    throw const FormatException('Configuration size outside transfer limit');
  }
  final random = Random.secure();
  final id = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
  final ticket = '@preview/$id';
  const chunk = 48 * 1024;
  var consumed = false;
  try {
    for (int i = 0; i < source.length; i += chunk) {
      final end = min(source.length, i + chunk);
      final bytes = source is Uint8List
          ? Uint8List.sublistView(source, i, end)
          : source.sublist(i, end);
      final result = await send(
        '$ticket/$i/${source.length}/${base64Encode(bytes)}',
      );
      if (result.isNotEmpty) {
        throw StateError('Configuration transfer interrupted');
      }
    }
    final result = await consume(ticket);
    consumed = true;
    return result;
  } finally {
    if (!consumed) {
      try {
        await send('$ticket/abort').timeout(const Duration(seconds: 2));
      } catch (_) {
        // Service restart clears all tickets. Otherwise the idle timer owns it.
      }
    }
  }
}
