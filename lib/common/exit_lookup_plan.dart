/// Zero-based indices into Request's stable diagnostic source order.
/// Prioritize ident.me ahead of api.myip.com, keep one primary and one
/// secondary source in the first wave, and back off failing sources without
/// removing them as a last-resort fallback.
class ExitLookupPlan {
  ExitLookupPlan({Duration Function()? elapsed})
    : _elapsed = elapsed ?? _monotonicClock();

  static const _primarySources = [3, 1];
  static const _secondarySources = [5, 0, 2, 4];
  static const _allSources = [3, 1, 5, 0, 2, 4];
  static const _backoffDurations = [
    Duration(minutes: 5),
    Duration(minutes: 30),
    Duration(hours: 2),
  ];

  static Duration Function() _monotonicClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  final Duration Function() _elapsed;
  final _failures = <int, int>{};
  final _tier = <int, int>{};
  final _coolUntil = <int, Duration>{};

  void _purgeExpired(Duration now) {
    _coolUntil.removeWhere((_, expires) => expires <= now);
  }

  bool isCooling(int index) {
    _purgeExpired(_elapsed());
    return _coolUntil.containsKey(index);
  }

  ({List<int> active, List<int> cooling}) plan() {
    _purgeExpired(_elapsed());
    List<int> ordered(bool cooling) {
      int? lead(List<int> sources) {
        for (final index in sources) {
          if (_coolUntil.containsKey(index) == cooling) return index;
        }
        return null;
      }

      final firstPrimary = lead(_primarySources);
      final firstSecondary = lead(_secondarySources);
      return [
        ?firstPrimary,
        ?firstSecondary,
        for (final index in _allSources)
          if (_coolUntil.containsKey(index) == cooling &&
              index != firstPrimary &&
              index != firstSecondary)
            index,
      ];
    }

    return (active: ordered(false), cooling: ordered(true));
  }

  List<int> order() {
    final current = plan();
    return [...current.active, ...current.cooling];
  }

  void succeeded(int index) {
    _failures.remove(index);
    _tier.remove(index);
    _coolUntil.remove(index);
  }

  void failed(int index, {required bool rateLimited}) {
    final now = _elapsed();
    _purgeExpired(now);
    final previousTier = _tier[index];
    if (rateLimited) {
      final nextTier = previousTier == null
          ? 1
          : (previousTier + 1).clamp(1, _backoffDurations.length - 1);
      _tier[index] = nextTier;
      _coolUntil[index] = now + _backoffDurations[nextTier];
      _failures.remove(index);
      return;
    }
    if (previousTier != null) {
      final nextTier = (previousTier + 1).clamp(
        0,
        _backoffDurations.length - 1,
      );
      _tier[index] = nextTier;
      _coolUntil[index] = now + _backoffDurations[nextTier];
      _failures.remove(index);
      return;
    }
    final count = (_failures[index] ?? 0) + 1;
    if (count >= 2) {
      _tier[index] = 0;
      _coolUntil[index] = now + _backoffDurations[0];
      _failures.remove(index);
    } else {
      _failures[index] = count;
    }
  }
}
