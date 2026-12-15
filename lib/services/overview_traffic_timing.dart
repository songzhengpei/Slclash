import 'package:fl_clash/models/common.dart';

/// Per-session dashboard presentation state. The caller owns the timer.
class OverviewTrafficTiming {
  bool _restoring = false;
  bool _animateTotal = true;
  bool get animateTotal => _animateTotal;

  void reset({required bool background}) {
    _restoring = background;
    _animateTotal = !background;
  }

  bool shouldPublish({
    required bool scheduled,
    required Traffic current,
    required Traffic next,
  }) {
    if (!next.up.isFinite ||
        !next.down.isFinite ||
        next.up < 0 ||
        next.down < 0) {
      return false;
    }
    final hasTraffic = next.up > 0 || next.down > 0;
    final firstTraffic = current.up == 0 && current.down == 0 && hasTraffic;
    if (!scheduled && !firstTraffic) return false;

    // A positive first snapshot on resume is already accumulated traffic.
    // After a genuinely idle snapshot, new traffic can fade in normally.
    _animateTotal = !_restoring || !hasTraffic;
    _restoring = false;
    return true;
  }
}
