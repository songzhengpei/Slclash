part of 'profile_source_commit.dart';

// Each source gate owns one slot. The uncommitted file plan is atomically
// promoted to pending *after* the matching SQLite receipt exists. The only
// code that marks the receipt committed is the transaction changing profiles.
const _pending = '.source-pending-v1';
const _scratch = '.source-scratch-v1';
const _table = 'profile_source_commit_v1';

StateError get _unsettled =>
    StateError('Unresolved profile source transaction');

Future<FileSystemEntityType> _kind(String path) async {
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type != FileSystemEntityType.notFound &&
      type != FileSystemEntityType.file &&
      type != FileSystemEntityType.directory) {
    throw _unsettled;
  }
  return type;
}

Future<bool> _directoryExists(Directory dir) async {
  final type = await _kind(dir.path);
  if (type == FileSystemEntityType.notFound) return false;
  if (type != FileSystemEntityType.directory) throw _unsettled;
  return true;
}

Future<bool> _fileExists(File file) async {
  final type = await _kind(file.path);
  if (type == FileSystemEntityType.notFound) return false;
  if (type != FileSystemEntityType.file) throw _unsettled;
  return true;
}

Future<String?> _fileDigest(File file) async {
  if (!await _fileExists(file)) return null;
  return (await sha256.bind(file.openRead()).first).toString();
}

Future<String?> _ownerValue(File marker) async {
  if (!await _fileExists(marker)) return null;
  if (await marker.length() != 32) throw _unsettled;
  final value = await marker.readAsString();
  if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(value)) throw _unsettled;
  return value;
}

/// Caller holds the id's source gate. Never replace a pending undo plan,
/// or mint a new owner before rollback has restored the original token.
Future<void> requireSettledProfileSource(String home, int id) async {
  final root = Directory(p.join(home, _pending));
  if ((await _directoryExists(root) &&
          await _kind(p.join(root.path, '$id')) !=
              FileSystemEntityType.notFound) ||
      await _kind(p.join(home, '.restore-pending')) !=
          FileSystemEntityType.notFound) {
    throw _unsettled;
  }
}

/// Caller holds all relevant source gates. Includes pending first imports
/// and deleted sources which may not have a visible SQLite profile row.
Future<void> requireSettledProfileSources(String home) async {
  final root = Directory(p.join(home, _pending));
  if (await _directoryExists(root) &&
      !await root.list(followLinks: false).isEmpty) {
    throw _unsettled;
  }
}

/// Only at cold startup, before other readers or mutations can begin.
/// Do not infer completion from timestamps, URL equality or id reuse.
Future<void> recoverProfileSources(Database db, String home) async {
  for (final parent in [_pending, _scratch]) {
    final dir = Directory(p.join(home, parent));
    if (!await _directoryExists(dir)) continue;
    final entries = await dir.list(followLinks: false).toList();
    for (final entry in entries) {
      final name = p.basename(entry.path);
      final id = int.tryParse(name);
      if (entry is! Directory || id == null || '$id' != name) throw _unsettled;
      final journal = _ProfileSourceJournal(db, home, id);
      if (parent == _pending) {
        await journal.resolve();
      } else {
        await journal.cleanScratch();
      }
    }
  }
}

class _ProfileSourceJournal {
  _ProfileSourceJournal(this.db, this.home, this.id);

  final Database db;
  final String home;
  final int id;
  Directory get pending => Directory(p.join(home, _pending, '$id'));
  Directory get scratch => Directory(p.join(home, _scratch, '$id'));
  File get source => File(p.join(home, profilesDirectoryName, '$id.yaml'));
  File get owner => profileOwnerFile(home, id);
  File get prior => File(p.join(pending.path, 'old'));
  File get plan => File(p.join(pending.path, 'plan'));
  File get token => File(p.join(pending.path, 'token'));
  late String receipt;

  Future<void> _checkParents() async {
    for (final dir in [
      source.parent,
      owner.parent,
      pending.parent,
      scratch.parent,
    ]) {
      await _directoryExists(dir);
    }
  }

  // Scratch contains only never-published or already-retired records. No
  // recursive deletion and no following links, including during recovery.
  Future<void> cleanScratch() async {
    if (!await _directoryExists(scratch)) return;
    final entries = await scratch.list(followLinks: false).toList();
    for (final file in entries) {
      if (file is! File ||
          !const {'old', 'plan', 'token'}.contains(p.basename(file.path))) {
        throw _unsettled;
      }
    }
    for (final file in entries) {
      await file.delete();
    }
    await scratch.delete();
  }

  File? _stagingFile(String? name) {
    final prefix = '.$id.yaml.';
    if (name == null ||
        !name.startsWith(prefix) ||
        !RegExp(
          r'^[0-9]+\.[0-9]+\.staging$',
        ).hasMatch(name.substring(prefix.length))) {
      return null;
    }
    return File(p.join(source.parent.path, name));
  }

  // Recovery may find a staged file left by a process killed before rename.
  // Only reclaim the precise candidate named by the receipt, never glob by id.
  Future<void> _discardCandidate(String? name, String? digest) async {
    final file = _stagingFile(name);
    if (file == null || digest == null) return;
    try {
      if (await _fileDigest(file) == digest) await file.delete();
    } on FileSystemException {
      // A cleanup failure cannot prevent a verified rollback.
    } on StateError {
      // A link or unexpected file type does not belong to this transaction.
    }
  }

  Future<void> _prepare(
    String? nextDigest,
    bool rotate,
    StagedProfileFile? staged,
  ) async {
    await requireSettledProfileSource(home, id);
    await _checkParents();
    final name = staged == null ? null : p.basename(staged.stagingPath);
    if (staged != null) {
      final candidate = _stagingFile(name);
      if (candidate == null ||
          !p.equals(staged.targetPath, source.path) ||
          !p.equals(staged.stagingPath, candidate.path) ||
          await _fileDigest(candidate) != nextDigest) {
        throw _unsettled;
      }
    }
    await cleanScratch();
    await scratch.create(recursive: true);
    await pending.parent.create(recursive: true);
    final copy = File(p.join(scratch.path, 'old'));
    if (await _fileExists(source)) await source.copy(copy.path);
    final oldOwner = await _ownerValue(owner);
    final bytes = utf8.encode(
      jsonEncode({
        'id': id,
        'nonce': _randomToken(),
        'old': await _fileDigest(copy),
        'next': nextDigest,
        'staging': name,
        'owner': oldOwner,
        'replacement': rotate ? _randomToken() : oldOwner,
      }),
    );
    receipt = sha256.convert(bytes).toString();
    await File(p.join(scratch.path, 'plan')).writeAsBytes(bytes, flush: true);
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS $_table ('
      'profile_id INTEGER PRIMARY KEY, digest TEXT NOT NULL, committed INTEGER NOT NULL)',
    );
    await db.customStatement(
      'INSERT OR REPLACE INTO $_table (profile_id, digest, committed) VALUES (?, ?, 0)',
      [id, receipt],
    );
    await scratch.rename(pending.path);
  }

  Future<T> run<T>({
    required String? nextDigest,
    required bool rotate,
    required Future<T> Function() update,
    required StagedProfileFile? staged,
    void Function(String)? onProgress,
  }) async {
    await _prepare(nextDigest, rotate, staged);
    late T result;
    try {
      onProgress?.call('prepared');
      await db.transaction(() async {
        result = await update();
        if (rotate) {
          await invalidateProfileOwner(home, id);
          onProgress?.call('owner-removed');
        }
        if (staged != null) {
          await staged.commit();
        } else if (await _fileExists(source)) {
          await source.delete();
        }
        onProgress?.call('installed');
        final changed = await db.customUpdate(
          'UPDATE $_table SET committed=1 '
          'WHERE profile_id=? AND digest=? AND committed=0',
          variables: [Variable.withInt(id), Variable.withString(receipt)],
        );
        if (changed != 1) throw _unsettled;
      });
    } catch (failure) {
      // Even a thrown COMMIT may have succeeded. Use the exact same
      // decision as cold startup before exposing the result to the caller.
      try {
        if (await resolve()) return result;
      } catch (_) {
        throw ProfileSourceRollbackFailure(failure, pending.path);
      }
      rethrow;
    }
    onProgress?.call('committed');
    if (!await resolve(onProgress: onProgress)) throw _unsettled;
    return result;
  }

  Future<bool> resolve({void Function(String)? onProgress}) async {
    await _checkParents();
    if (!await _directoryExists(pending) ||
        await _directoryExists(scratch) ||
        !await _fileExists(plan) ||
        await plan.length() > 1024) {
      throw _unsettled;
    }
    final bytes = await plan.readAsBytes();
    final digest = sha256.convert(bytes).toString();
    final row = await db
        .customSelect(
          'SELECT committed FROM $_table WHERE profile_id=? AND digest=?',
          variables: [Variable.withInt(id), Variable.withString(digest)],
        )
        .getSingle();
    final committed = switch (row.read<int>('committed')) {
      0 => false,
      1 => true,
      _ => throw _unsettled,
    };
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (data['id'] != id) throw _unsettled;
    final old = data['old'] as String?;
    final next = data['next'] as String?;
    final before = data['owner'] as String?;
    final after = data['replacement'] as String?;
    final desired = committed ? after : before;
    final current = await _fileDigest(source);
    final marker = await _ownerValue(owner);
    // A token can be absent between invalidation and installation. Never
    // replace another writer's data or publish an unverified source.
    if (marker != desired && (marker != null || before == after)) {
      throw _unsettled;
    }
    if (committed) {
      if (current != next) throw _unsettled;
    } else if (current != old) {
      if (current != next || await _fileDigest(prior) != old) throw _unsettled;
      if (old == null) {
        await source.delete();
      } else {
        await prior.rename(source.path);
      }
    }
    // A new marker lets Android reclaim old snapshots. Publish it only
    // after SQLite has durably selected this lifetime, never before.
    if (marker == null && desired != null) {
      await owner.parent.create(recursive: true);
      if (await _fileExists(token)) await token.delete();
      await token.writeAsString(desired, flush: true);
      await token.rename(owner.path);
    }
    if (!committed) await _discardCandidate(data['staging'] as String?, next);
    await pending.rename(scratch.path);
    onProgress?.call('retired');
    try {
      await cleanScratch();
    } on FileSystemException {
      // Recovery and the next write both retry retired scratch cleanup.
    }
    return committed;
  }
}
