import 'package:flutter/animation.dart';

abstract final class SurgeNavTiming {
  static const duration = Duration(milliseconds: 300);
  static const curve = Cubic(0.24, 0.08, 0.20, 1.0);

  /// Signed distance in pages and the last observed speed in pages/second.
  static ({Duration duration, Curve curve}) transition(
    double delta, {
    double? velocity,
  }) {
    final distance = delta.abs();
    final ms = distance < 1
        ? 120 + (180 * distance).round()
        : duration.inMilliseconds + (20 * (distance - 1).clamp(0, 2)).round();
    final time = Duration(milliseconds: ms);
    if (velocity == null || distance == 0) {
      return (duration: time, curve: curve);
    }

    // A cubic starts with slope y1/x1. Carry forward the current speed,
    // or start in the new direction immediately when reversing.
    final slope = velocity * delta > 0
        ? (velocity * ms / (1000 * delta)).clamp(0.6, 3.8)
        : 1.25;
    return (duration: time, curve: Cubic(0.24, 0.24 * slope, 0.32, 1));
  }
}
