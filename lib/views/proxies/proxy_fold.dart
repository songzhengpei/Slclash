import 'package:flutter/material.dart';

/// Shares one clock across groups, including when a second tap reverses a fold.
class ProxyFoldMotion {
  ProxyFoldMotion(TickerProvider vsync)
    : clock = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 220),
        value: 1,
      );

  final AnimationController clock;
  final _heights = <String, Tween<double>>{};

  double? height(String group) {
    if (clock.isCompleted) return null;
    return _heights[group]?.transform(
      Curves.easeInOutCubic.transform(clock.value),
    );
  }

  void toggle({
    required String group,
    required bool opening,
    required double extent,
    required bool reduced,
  }) {
    if (reduced) {
      finish();
      return;
    }
    if (clock.isCompleted) _heights.clear();
    final start = height(group) ?? (opening ? 0.0 : extent);
    for (final entry in _heights.entries) {
      entry.value.begin = height(entry.key);
    }
    _heights[group] = Tween(begin: start, end: opening ? extent : 0.0);
    clock.forward(from: 0);
  }

  void finish() {
    if (!clock.isCompleted) clock.value = 1;
  }

  void dispose() => clock.dispose();
}
