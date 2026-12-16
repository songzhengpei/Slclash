import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/path.dart';
import 'package:path/path.dart' as p;

/// Leave room for Action fields and other concurrent Binder transactions.
/// Budget the *outer* JSON string in UTF-16 units, including escaped quotes.
const providerInlineUnits = 32 * 1024;
const providerPayloadLimit = 20 * 1024 * 1024;
const _headerLimit = 16 * 1024;
const _directory = '.provider-ipc-v1';

bool canInlineProvider(String wire) =>
    jsonEncode(wire).length <= providerInlineUnits &&
    // Conservatively send supplementary characters via the file path.
    !wire.codeUnits.any((unit) => unit >= 0xd800 && unit <= 0xdfff);

/// A reference contains no caller-selected filesystem path. The digest covers
/// the target, generation, method and bytes together.
Future<T> withProviderFile<T>({
  required Map<String, String> header,
  required Object content,
  required Future<T> Function(String descriptor) invoke,
}) async {
  final home = await appPath.homeDirPath;
  final ticket = await _stage(home, header, content);
  try {
    return await invoke(ticket.descriptor);
  } finally {
    // Go claims the file before reading. If the call never reached Go, the
    // producer still owns it. Never mask the actual outcome with cleanup.
    await _discard(ticket.path);
  }
}

Future<void> _discard(String path) async {
  try {
    if (await FileSystemEntity.type(p.dirname(path), followLinks: false) ==
        FileSystemEntityType.directory) {
      await File(path).delete();
    }
  } on FileSystemException {
    // Already claimed, or retried by the next core startup sweep.
  }
}

// Do CPU-heavy encoding and hashing outside the UI isolate. Keep the invoke
// closure (which can reference MethodChannel) out of this isolate's capture.
Future<({String path, String descriptor})> _stage(
  String home,
  Map<String, String> header,
  Object content,
) => Isolate.run(() async {
  final prefix = utf8.encode('${jsonEncode(header)}\n');
  final bytes = content is String ? utf8.encode(content) : content as List<int>;
  if (!p.isAbsolute(home) ||
      bytes.isEmpty ||
      bytes.length > providerPayloadLimit ||
      prefix.length > _headerLimit) {
    throw const FormatException('Invalid provider payload size or home');
  }
  final dir = Directory(p.join(home, _directory));
  await dir.create();
  if (await FileSystemEntity.type(dir.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw const FormatException('Invalid provider staging directory');
  }
  final rng = Random.secure();
  final id = List.generate(
    16,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  final tmp = File(p.join(dir.path, '$id.part'));
  final ready = p.join(dir.path, '$id.ready');
  await tmp.create(exclusive: true);
  try {
    final stream = tmp.openWrite();
    stream.add(prefix);
    stream.add(bytes);
    await stream.close();
    final digest = await sha256.bind(tmp.openRead()).single;
    final descriptor = jsonEncode({
      'providerFile': {
        'id': id,
        'length': prefix.length + bytes.length,
        'sha256': digest.toString(),
      },
    });
    await tmp.rename(ready);
    return (path: ready, descriptor: descriptor);
  } catch (_) {
    await _discard(tmp.path);
    rethrow;
  }
});
