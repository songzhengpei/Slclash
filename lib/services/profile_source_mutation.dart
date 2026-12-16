import 'dart:async';

enum ProfileSourceMutationOutcome { committed, superseded }

final class ProfileSourceMutationToken {
  const ProfileSourceMutationToken._(
    this.profileId,
    this.generation,
    this._state,
  );

  final int profileId;
  final int generation;
  final _ProfileSourceMutationState _state;
}

final class _ProfileSourceMutationState {
  int generation = 0;
  Future<void> tail = Future<void>.value();
}

/// Owns source-file lifetimes and final commits independently per profile id.
///
/// Downloading, staging, and validation happen before [commit]. The callback is
/// the non-interleavable authoritative section for that profile only.
final class ProfileSourceMutationOwner {
  final Map<int, _ProfileSourceMutationState> _states = {};

  // Restores share the archive and preferences even for disjoint source ids.
  Future<void> _restoreTail = Future<void>.value();
  Future<void> _newProfileTail = Future<void>.value();

  // Advance even on a failed transaction. A materializer outside the gate
  // might have observed a temporary file that was subsequently rolled back.
  int _sourceRevision = 0;

  /// Reserve all source gates at once, including IDs not yet discovered by
  /// the DB query. Never acquire a nested gate or call the core from [read].
  /// Unlike a restore, a snapshot does not supersede queued source updates.
  Future<T> readAllCommitted<T>(Future<T> Function(int revision) read) async {
    final release = Completer<void>();
    final predecessors = {
      _restoreTail,
      _newProfileTail,
      for (final state in _states.values) state.tail,
    };
    _restoreTail = _newProfileTail = release.future;
    for (final state in _states.values) {
      state.tail = release.future;
    }
    try {
      await Future.wait(predecessors);
      return await read(_sourceRevision);
    } finally {
      release.complete();
    }
  }

  _ProfileSourceMutationState _stateFor(int profileId) => _states.putIfAbsent(
    profileId,
    () => _ProfileSourceMutationState()..tail = _newProfileTail,
  );

  ProfileSourceMutationToken begin(int profileId) {
    final state = _stateFor(profileId);
    return ProfileSourceMutationToken._(profileId, ++state.generation, state);
  }

  Future<T> readCommitted<T>(int id, Future<T> Function() read) async {
    final state = _stateFor(id);
    final predecessor = state.tail;
    final release = Completer<void>();
    state.tail = release.future;
    await predecessor;
    try {
      return await read();
    } finally {
      release.complete();
    }
  }

  bool isCurrent(ProfileSourceMutationToken token) =>
      identical(_states[token.profileId], token._state) &&
      token.generation == token._state.generation;

  Future<ProfileSourceMutationOutcome> commit(
    ProfileSourceMutationToken token,
    Future<void> Function() transaction,
  ) async {
    final state = token._state;
    final predecessor = state.tail;
    final release = Completer<void>();
    state.tail = release.future;
    await predecessor;
    try {
      if (!isCurrent(token)) {
        return ProfileSourceMutationOutcome.superseded;
      }
      ++_sourceRevision;
      await transaction();
      return ProfileSourceMutationOutcome.committed;
    } finally {
      release.complete();
    }
  }

  /// Invalidates every token issued for [profileId] before waiting for the
  /// profile's active commit, then runs deletion under the same commit gate.
  Future<void> invalidateAndCommit(
    int profileId,
    Future<void> Function() transaction,
  ) async {
    final state = _stateFor(profileId);
    ++state.generation;
    final predecessor = state.tail;
    final release = Completer<void>();
    state.tail = release.future;
    await predecessor;
    try {
      ++_sourceRevision;
      await transaction();
    } finally {
      release.complete();
    }
  }

  /// Reserves all affected per-profile gates together for a restore/import
  /// transaction. Generations are invalidated before waiting on active commits.
  Future<void> invalidateAndCommitAll(
    Iterable<int> profileIds,
    Future<void> Function() transaction, {
    bool replaceAll = false,
  }) async {
    // Install one fence synchronously, including ids first seen while waiting.
    // Never acquire another profile gate from inside the transaction.
    final ids = {...profileIds, if (replaceAll) ..._states.keys};
    final states = ids.map(_stateFor).toList();
    final release = Completer<void>();
    final predecessors = {_restoreTail, for (final state in states) state.tail};
    _restoreTail = release.future;
    if (replaceAll) _newProfileTail = release.future;
    for (final state in states) {
      ++state.generation;
      state.tail = release.future;
    }
    try {
      await Future.wait(predecessors);
      ++_sourceRevision;
      await transaction();
      // In-flight requests issued against the old rows must not replace the
      // newly restored sources. A failed restore leaves queued requests valid.
      for (final state in states) {
        ++state.generation;
      }
    } finally {
      release.complete();
    }
  }
}

final profileSourceMutationOwner = ProfileSourceMutationOwner();
