part of 'restore_service.dart';

/// The only mutable data shared with startup is a single SQLite receipt.
/// The receipt identifies the exact plan, including its random transaction id.
/// Only the transaction that replaces the rows can turn it into a commit.
class _RestoreJournal {
  _RestoreJournal(this.service);

  final RestoreService service;
  RestorePaths get paths => service.paths;
  Database get db => service.database;
  String get home => p.dirname(paths.profilesDirectory);
  Directory get pending => Directory(p.join(home, '.restore-pending'));
  Directory get obsolete => Directory(p.join(home, '.restore-obsolete'));
  Directory get generations => Directory(p.join(home, '.provider-generations'));
  Directory get stagedRoot =>
      Directory(p.join(pending.path, 'generation-root'));
  bool _createGenerationRoot = false;
  File get plan => File(p.join(pending.path, 'plan'));
  File get restored => File(p.join(pending.path, 'restored'));
  File get settings => File(p.join(pending.path, 'settings'));
  File get compensating => File(p.join(pending.path, 'compensating'));
  File _new(int index) => File(p.join(pending.path, 'new-$index'));
  String _old(int index) => p.join(pending.path, 'old-$index');
  static const _maxPlan = 4 * 1024 * 1024;
  static const _invalid = RestoreValidationException(
    'cannot establish a consistent restore record',
  );

  static Future<FileSystemEntityType> _type(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.directory &&
        type != FileSystemEntityType.notFound) {
      throw _invalid;
    }
    return type;
  }

  // Recheck parents on recovery. An interrupted swap never authorizes
  // reading, writing or deleting a replacement link.
  Future<void> _checkTarget(String target) async {
    if (!p.isWithin(home, target)) throw _invalid;
    var parent = p.dirname(target);
    while (!p.equals(parent, home)) {
      if (!p.isWithin(home, parent)) throw _invalid;
      if (await _type(parent) == FileSystemEntityType.file) throw _invalid;
      parent = p.dirname(parent);
    }
  }

  String _target(String key) {
    if (key == 'archive' && paths.workerUnifiedArchivePath != null) {
      return paths.workerUnifiedArchivePath!;
    }
    final match = RegExp(
      r'^(profile|script|owner|provider):(-?[0-9]+)$',
    ).firstMatch(key);
    if (match == null) throw _invalid;
    final id = int.parse(match[2]!);
    if ('$id' != match[2]) throw _invalid;
    return switch (match[1]) {
      'profile' => p.join(paths.profilesDirectory, '$id.yaml'),
      'script' => p.join(paths.scriptsDirectory, '$id.js'),
      'owner' => profileOwnerFile(home, id).path,
      'provider' => p.join(home, '.provider-generations', '$id'),
      _ => throw _invalid,
    };
  }

  static String _nonce() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static String _digest(List<int> data) => sha256.convert(data).toString();

  static const _table = 'restore_commit_record';
  late final String _id;
  final _entries = <_RestoreEntry>[];
  Config? _previous;
  Config? _next;
  String? _davHash;

  Future<void> prepare(
    Map<String, List<int>?> targets,
    Config? previous,
    Config? next,
  ) async {
    if (await _type(pending.path) != FileSystemEntityType.notFound) {
      throw _invalid;
    }
    await pending.create(recursive: true);
    try {
      await service.prepareRestore?.call();
      // Write and flush ALL incoming bytes before the first live rename.
      // Only the cache generation marker changes. Existing core instances
      // may continue to read and write their own generation.
      for (final item in targets.entries) {
        final key = item.key;
        final target = _target(key);
        await _checkTarget(target);
        final type = await _type(target);
        final exists = type != FileSystemEntityType.notFound;
        if (type == FileSystemEntityType.directory) throw _invalid;
        final data = exists && key.startsWith('owner:')
            ? (item.value ?? utf8.encode(_nonce()))
            : item.value;
        if (!exists && data == null) continue;
        if (data != null) {
          await _new(_entries.length).writeAsBytes(data, flush: true);
        }
        _entries.add(
          _RestoreEntry(key, exists, data == null ? null : _digest(data)),
        );
      }
      // Legacy startup distinguishes absence from an empty generation root.
      // A staged directory acts as a receipt for the mkdir, including a
      // process death before the first generation file is installed.
      _createGenerationRoot =
          targets.keys.any((k) => k.startsWith('provider:')) &&
          await _type(generations.path) == FileSystemEntityType.notFound;
      if (_createGenerationRoot) await stagedRoot.create();
      final bytes = utf8.encode(
        jsonEncode({
          'version': 1,
          'nonce': _nonce(),
          'createGenerationRoot': _createGenerationRoot,
          'entries': _entries.map((entry) => entry.toJson()).toList(),
          if (next != null) ...{
            'previous': previous == null ? null : backupConfigJson(previous),
            'next': backupConfigJson(next),
            'davHash': _digest(utf8.encode(jsonEncode(next.davProps))),
          },
        }),
      );
      if (bytes.length > _maxPlan) throw _invalid;
      _id = _digest(bytes);
      final staged = File('${plan.path}.tmp');
      await staged.writeAsBytes(bytes, flush: true);
      await db.customStatement(
        'CREATE TABLE IF NOT EXISTS $_table ('
        'slot INTEGER PRIMARY KEY CHECK (slot=1), '
        'restore_id TEXT NOT NULL, committed INTEGER NOT NULL)',
      );
      await db.customStatement(
        'INSERT OR REPLACE INTO $_table '
        '(slot, restore_id, committed) VALUES (1, ?, 0)',
        [_id],
      );
      await staged.rename(plan.path);
    } catch (_) {
      // No live data has been touched. Failure to remove the staging
      // directory leaves a startup barrier, never an untracked swap.
      await finish();
      rethrow;
    }
  }

  Future<void> recordCommit() async {
    final changed = await db.customUpdate(
      'UPDATE $_table SET committed=1 WHERE slot=1 '
      'AND committed=0 AND restore_id=?',
      variables: [Variable.withString(_id)],
    );
    if (changed != 1) throw _invalid;
  }

  Future<bool> committed() async {
    final row = await db
        .customSelect('SELECT restore_id, committed FROM $_table WHERE slot=1')
        .getSingle();
    if (row.read<String>('restore_id') != _id) throw _invalid;
    final value = row.read<int>('committed');
    if (value != 0 && value != 1) throw _invalid;
    return value == 1;
  }

  Future<void> install() async {
    if (_createGenerationRoot) {
      if (await _type(generations.path) != FileSystemEntityType.notFound ||
          await _type(stagedRoot.path) != FileSystemEntityType.directory) {
        throw _invalid;
      }
      await stagedRoot.rename(generations.path);
    }
    for (final (index, entry) in _entries.indexed) {
      final target = _target(entry.key);
      await _checkTarget(target);
      final type = await _type(target);
      if ((type != FileSystemEntityType.notFound) != entry.existed) {
        throw _invalid;
      }
      if (entry.existed) {
        if (type != FileSystemEntityType.file) throw _invalid;
        await File(target).rename(_old(index));
        service.onProgress?.call('old-moved', index);
      }
      if (entry.hash != null) {
        await File(target).parent.create(recursive: true);
        await _new(index).rename(target);
        service.onProgress?.call('new-installed', index);
      }
    }
  }

  Future<void> rollbackFiles() async {
    // Rename the candidate back to its own slot before putting the old
    // entity back. Each completed rename is its own durable progress marker.
    for (var index = _entries.length - 1; index >= 0; --index) {
      final entry = _entries[index];
      final target = _target(entry.key);
      await _checkTarget(target);
      final old = _old(index);
      final oldType = await _type(old);
      var current = await _type(target);
      if (entry.existed && oldType == FileSystemEntityType.notFound) {
        if (current == FileSystemEntityType.notFound) throw _invalid;
        continue; // Not moved yet, or already rolled back.
      }
      if (entry.hash != null &&
          await _type(_new(index).path) == FileSystemEntityType.notFound &&
          current != FileSystemEntityType.notFound) {
        if (current != FileSystemEntityType.file ||
            (await sha256.bind(File(target).openRead()).first).toString() !=
                entry.hash) {
          // A later writer owns this value. Keep both versions for repair.
          throw _invalid;
        }
        await File(target).rename(_new(index).path);
        current = FileSystemEntityType.notFound;
        service.onProgress?.call('rollback-moved', index);
      }
      if (!entry.existed) continue;
      if (current != FileSystemEntityType.notFound ||
          oldType != FileSystemEntityType.file) {
        throw _invalid;
      }
      await File(old).rename(target);
      service.onProgress?.call('old-restored', index);
    }
    if (_createGenerationRoot &&
        await _type(stagedRoot.path) == FileSystemEntityType.notFound &&
        await _type(generations.path) == FileSystemEntityType.directory &&
        await generations.list(followLinks: false).isEmpty) {
      await generations.delete();
    }
    // Settings compensation can fail independently. Never inspect or undo
    // files again after this point, even after a later edit or deletion.
    await plan.rename(restored.path);
  }

  Future<void> _cleanObsolete() async {
    if (await _type(obsolete.path) == FileSystemEntityType.notFound) return;
    // Never recursively delete any directory tree.
    await for (final entity in obsolete.list(followLinks: false)) {
      if (entity is Directory && p.basename(entity.path) == 'generation-root') {
        await entity.delete();
        continue;
      }
      if (entity is! File ||
          !RegExp(
            r'^(plan(\.tmp)?|settings|compensating|restored|(old|new)-[0-9]+)$',
          ).hasMatch(p.basename(entity.path))) {
        throw _invalid;
      }
      await entity.delete();
    }
    await obsolete.delete();
  }

  Future<void> finishCommitted() async {
    try {
      await finish();
    } on FileSystemException {
      // The database receipt is authoritative. The barrier stays closed
      // until the next startup or import can retry this rename.
      service.onProgress?.call('cleanup-deferred', null);
    }
  }

  Future<void> finish() async {
    // Never tear down the undo records in-place. After the rename no reader
    // will mistake half-cleaned state for an unfinished rollback.
    await pending.rename(obsolete.path);
    try {
      await _cleanObsolete();
    } on FileSystemException {
      // A subsequent startup retries private scratch cleanup.
    }
  }

  Future<void> recover() async {
    await _cleanObsolete();
    if (await _type(pending.path) == FileSystemEntityType.notFound) return;
    final filesRestored =
        await _type(restored.path) == FileSystemEntityType.file;
    final manifest = filesRestored ? restored : plan;
    if (await _type(manifest.path) == FileSystemEntityType.notFound) {
      // A kill during staging cannot have installed any file. Never infer
      // this state when there is evidence of live data having been moved.
      await for (final entity in pending.list(followLinks: false)) {
        if (entity is Directory &&
            entity.path == stagedRoot.path &&
            await entity.list(followLinks: false).isEmpty) {
          continue;
        }
        if (entity is! File ||
            !RegExp(
              r'^(plan\.tmp|new-[0-9]+)$',
            ).hasMatch(p.basename(entity.path))) {
          throw _invalid;
        }
      }
      return finish();
    }
    if (await manifest.length() > _maxPlan) throw _invalid;
    final bytes = await manifest.readAsBytes();
    _id = _digest(bytes);
    // A missing, mismatched or unreadable database is not proof of failure.
    // Do not touch either version in that case.
    if (await committed()) return finish();
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (data['version'] != 1) throw _invalid;
    _createGenerationRoot = data['createGenerationRoot'] == true;
    for (final raw in data['entries'] as List) {
      final entry = _RestoreEntry(
        raw['key'] as String,
        raw['exists'] as bool,
        raw['hash'] as String?,
      );
      if (!filesRestored) await _checkTarget(_target(entry.key));
      _entries.add(entry);
    }
    if (data['next'] != null) {
      _davHash = data['davHash'] as String;
      _next = Config.fromJson(data['next']);
      if (data['previous'] != null) {
        _previous = Config.fromJson(data['previous']);
      }
    }
    if (!filesRestored) await rollbackFiles();
    final retry = await _type(compensating.path) == FileSystemEntityType.file;
    if (_next != null &&
        (retry || await _type(settings.path) == FileSystemEntityType.file)) {
      final config = await service.readConfig!();
      final previous = _previous?.copyWith(davProps: config?.davProps);
      // SharedPreferences can update its cache before reporting a failed
      // write. Only an unacknowledged compensation can retry an equal value,
      // including removal of a first-install preference.
      if (_digest(utf8.encode(jsonEncode(config?.davProps))) == _davHash &&
          (config?.copyWith(davProps: null) == _next ||
              (retry && config == previous))) {
        if (!retry) await settings.rename(compensating.path);
        if (!await service._undoSettings(config, previous)) throw _invalid;
        await compensating.delete();
      }
    }
    await finish();
  }
}

class _RestoreEntry {
  const _RestoreEntry(this.key, this.existed, this.hash);

  final String key;
  final bool existed;
  final String? hash;

  Map<String, dynamic> toJson() => {
    'key': key,
    'exists': existed,
    'hash': hash,
  };
}
