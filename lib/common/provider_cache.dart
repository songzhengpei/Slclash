import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// A previous Go fetcher may still be writing its own cache after an import.
/// Capture one generation per materialization, for both proxies and rules.
class ProviderCache {
  const ProviderCache._(this.directory, this.versioned);

  final String directory;
  final bool versioned;

  static Future<ProviderCache> read(String profilesPath, int id) async {
    final home = p.dirname(profilesPath);
    final pending = p.join(home, '.restore-pending');
    final root = p.join(home, '.provider-generations');
    final marker = File(p.join(root, '$id'));
    final legacy = p.join(profilesPath, 'providers', '$id');
    Future<FileSystemEntityType> type(String path) =>
        FileSystemEntity.type(path, followLinks: false);
    Future<void> checkStable() async {
      if (await type(pending) != FileSystemEntityType.notFound) {
        throw StateError('Backup restore in progress');
      }
    }

    await checkStable();
    final rootType = await type(root);
    if (rootType != FileSystemEntityType.directory &&
        rootType != FileSystemEntityType.notFound) {
      throw StateError('Invalid provider generation directory');
    }
    final markerType = await type(marker.path);
    if (markerType == FileSystemEntityType.notFound) {
      await checkStable();
      return ProviderCache._(legacy, false);
    }
    if (markerType != FileSystemEntityType.file ||
        await marker.length() != 32) {
      throw StateError('Invalid provider generation');
    }
    final token = await marker.readAsString();
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(token)) {
      throw StateError('Invalid provider generation');
    }
    await checkStable();
    return ProviderCache._(p.join(legacy, token), true);
  }

  String file(String type, String digest) => p.join(directory, type, digest);

  // Keep in sync with providerCacheName in core/media_offline.go.
  // Frame UTF-8 bytes by length so punctuation cannot merge adjacent values.
  // Only the digest is written to a filename.
  static String httpName(String url, Map definition, Object? tls) {
    final roots = tls is Map ? tls['custom-certifactes'] : null;
    final headers =
        definition.entries
            .where((entry) => entry.key.toString().toLowerCase() == 'header')
            .toList()
          ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
    if ((roots == null || (roots is List && roots.isEmpty)) &&
        headers.every(
          (item) =>
              item.value == null ||
              (item.value is Map && (item.value as Map).isEmpty),
        )) {
      // Ordinary URL-only caches predate the scoped filename convention.
      return md5.convert(utf8.encode(url)).toString();
    }
    final bytes = BytesBuilder(copy: false);
    void add(String kind, Object? value) {
      final part = utf8.encode(value.toString());
      bytes.add(ascii.encode('$kind${part.length}:'));
      bytes.add(part);
    }

    add('u', url);
    for (final entry in headers) {
      final map = entry.value;
      if (map == null) continue;
      add('h', entry.key);
      if (map is! Map) throw const FormatException('Invalid provider headers');
      final names = map.keys.toList()
        ..sort((a, b) => a.toString().compareTo(b.toString()));
      for (final name in names) {
        add('k', name);
        final value = map[name];
        for (final v in value is List ? value : [value]) {
          add('v', v);
        }
      }
    }
    if (roots != null) {
      for (final root in roots is List ? roots : [roots]) {
        add('c', root);
      }
    }
    return 'v1-${sha256.convert(bytes.takeBytes())}';
  }

  String httpFile(String type, String url, Map definition, Object? tls) =>
      file(type, httpName(url, definition, tls));

  // An HTTP provider's original path may point straight at a retired cache.
  bool allowConfiguredPath(Object? type) => type == 'file';
}
