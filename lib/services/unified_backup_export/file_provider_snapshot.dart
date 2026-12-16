part of 'source_snapshot.dart';

typedef BackupFileProviders = ({
  int profileId,
  String owner,
  bool Function() current,
  Future<List<ExternalProvider>> Function() providers,
});

/// A file name in a subscription is not authorization to read it. Require
/// a live, unambiguous Proxy provider in the selected local profile.
class _FileProviderSnapshot {
  _FileProviderSnapshot(this.home, this.authority, this.sources);

  final String home;
  final BackupFileProviders authority;
  final List<Uint8List> sources;
  final _captured = <String, (ExternalProvider, Uint8List)>{};
  int _remaining = const BackupLimits().maxEntryBytes;
  late final _initial = authority.providers();

  late final _claims = _countClaims();
  Map<String, int> _countClaims() {
    final claims = <String, int>{};
    for (final bytes in sources) {
      final root = loadYaml(utf8.decode(bytes));
      if (root is! YamlMap) throw const FormatException('Invalid profile');
      for (final key in ['proxy-providers', 'rule-providers']) {
        final definitions = root[key];
        if (definitions is! Map) continue;
        for (final provider in definitions.values) {
          if (provider is! Map || provider['type'] != 'file') continue;
          final path = provider['path'];
          if (path is! String) continue;
          final target = p.normalize(p.join(home, path)).toLowerCase();
          claims[target] = (claims[target] ?? 0) + 1;
        }
      }
    }
    return claims;
  }

  Never _changed() => throw StateError('File Provider changed; retry backup');

  Future<void> _checkOwner() async {
    final file = profileOwnerFile(home, authority.profileId);
    if (!authority.current() ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(authority.owner) ||
        await FileSystemEntity.type(file.parent.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.length() != 32 ||
        await file.readAsString() != authority.owner ||
        !authority.current()) {
      _changed();
    }
  }

  Future<Uint8List> _read(String path, int limit) async {
    final file = File(path);
    if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.length() > limit) {
      _changed();
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > limit || !authority.current()) _changed();
    return bytes;
  }

  Future<Uint8List> read(String name, String path) async {
    // Only a simple YAML leaf in Mihomo home. In particular exclude its
    // runtime configuration, profile directories, caches and hidden files.
    if (!RegExp(r'^[A-Za-z0-9_-]+\.ya?ml$').hasMatch(path) ||
        const {'config.yaml', 'config.yml'}.contains(path.toLowerCase())) {
      throw const FormatException('Unsupported local Provider path');
    }
    final target = p.normalize(p.join(home, path));
    if (_claims[target.toLowerCase()] != 1) _changed();
    final providers = await _initial;
    final provider = providers.where((item) => item.name == name).singleOrNull;
    if (provider == null ||
        provider.type != 'Proxy' ||
        provider.vehicleType != 'File' ||
        provider.generation?.isNotEmpty != true ||
        provider.path != target ||
        provider.count <= 0 ||
        providers.where((item) => item.path == target).length != 1) {
      _changed();
    }
    await _checkOwner();
    final bytes = await _read(target, _remaining);
    _remaining -= bytes.length;
    _captured[target] = (provider, bytes);
    return bytes;
  }

  Future<void> verifyRuntime() async {
    final current = await authority.providers();
    for (final entry in _captured.values) {
      if (current.where((p) => p.name == entry.$1.name).singleOrNull !=
          entry.$1) {
        _changed();
      }
    }
  }

  Future<void> verifyFiles() async {
    await _checkOwner();
    for (final entry in _captured.entries) {
      final before = entry.value.$2;
      final after = await _read(entry.key, before.length);
      if (!const ListEquality<int>().equals(before, after)) _changed();
    }
    if (!authority.current()) _changed();
  }
}
