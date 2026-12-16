import 'dart:io';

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
    if (markerType != FileSystemEntityType.file || await marker.length() != 32) {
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

  // An HTTP provider's original path may point straight at a retired cache.
  bool allowConfiguredPath(Object? type) => !versioned || type == 'file';
}
