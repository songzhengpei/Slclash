/// Zero-based indices into Request's stable diagnostic source order.
/// Keep one country-only endpoint and one potential organization source in
/// the first wave. Failures only change priority, never remove a fallback.
class ExitLookupPlan {
  final _clock = Stopwatch()..start();
  final _failures = <int, int>{};
  final _coolUntil = <int, Duration>{};

  List<int> order() {
    final now = _clock.elapsed;
    _coolUntil.removeWhere((_, expires) => expires <= now);
    int lead(List<int> sources) => sources.firstWhere(
      (index) => !_coolUntil.containsKey(index),
      orElse: () => sources.first,
    );
    final first = [lead(const [1, 3]), lead(const [5, 0, 2, 4])];
    return [
      ...first,
      for (final cooling in [false, true])
        for (var i = 0; i < 6; i++)
          if (!first.contains(i) && _coolUntil.containsKey(i) == cooling) i,
    ];
  }

  void succeeded(int index) {
    _failures.remove(index);
    _coolUntil.remove(index);
  }

  void failed(int index, {required bool rateLimited}) {
    final count = (_failures[index] ?? 0) + 1;
    if (rateLimited || count >= 2) {
      _coolUntil[index] = _clock.elapsed + const Duration(minutes: 5);
      _failures.remove(index);
    } else {
      _failures[index] = count;
    }
  }
}
