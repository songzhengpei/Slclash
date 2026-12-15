import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/services/overview_traffic_timing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const idle = Traffic();
  const upload = Traffic(up: 1);
  const download = Traffic(down: 1);
  const both = Traffic(up: 50, down: 100);

  for (final first in [upload, download, both]) {
    test('the first $first bypasses an idle opening tick exactly once', () {
      final timing = OverviewTrafficTiming();
      var current = idle;
      final updates = <int>[];
      for (var second = 0; second <= 10; second++) {
        final sample = second < 2
            ? idle
            : second == 2
            ? first
            : Traffic(up: second * 100);
        if (timing.shouldPublish(
              scheduled: second % 5 == 0,
              current: current,
              next: sample,
            ) &&
            sample != current) {
          current = sample;
          updates.add(second);
        }
        expect(timing.animateTotal, isTrue);
      }
      expect(updates, [2, 5, 10]);
    });
  }

  test('resume commits the existing total without a fresh start reveal', () {
    for (final previous in [idle, upload, both]) {
      final timing = OverviewTrafficTiming()..reset(background: true);
      expect(
        timing.shouldPublish(scheduled: true, current: previous, next: both),
        isTrue,
      );
      expect(timing.animateTotal, isFalse);
      expect(
        timing.shouldPublish(scheduled: false, current: both, next: download),
        isFalse,
      );
      expect(timing.animateTotal, isFalse);
      expect(
        timing.shouldPublish(scheduled: true, current: both, next: download),
        isTrue,
      );
      expect(timing.animateTotal, isTrue);
    }
  });

  test('idle on resume leaves the next real foreground sample animatable', () {
    final timing = OverviewTrafficTiming()..reset(background: true);
    expect(
      timing.shouldPublish(scheduled: true, current: idle, next: idle),
      isTrue,
    );
    expect(
      timing.shouldPublish(scheduled: false, current: idle, next: upload),
      isTrue,
    );
    expect(timing.animateTotal, isTrue);
  });

  test('stop and fresh session discard an outstanding background restore', () {
    final timing = OverviewTrafficTiming()..reset(background: true);
    timing.reset(background: false);
    expect(
      timing.shouldPublish(scheduled: true, current: idle, next: download),
      isTrue,
    );
    expect(timing.animateTotal, isTrue);
    expect(
      timing.shouldPublish(scheduled: false, current: download, next: both),
      isFalse,
    );
    // Smart pause keeps existing counters. Its next scheduled snapshot is valid.
    timing.reset(background: false);
    expect(
      timing.shouldPublish(scheduled: true, current: download, next: both),
      isTrue,
    );
    expect(timing.animateTotal, isTrue);
  });

  test('invalid totals cannot consume the first valid snapshot on resume', () {
    final timing = OverviewTrafficTiming()..reset(background: true);
    for (final invalid in const [
      Traffic(up: -1, down: 23),
      Traffic(up: double.nan),
      Traffic(down: double.infinity),
    ]) {
      expect(
        timing.shouldPublish(scheduled: true, current: idle, next: invalid),
        isFalse,
      );
    }
    expect(
      timing.shouldPublish(scheduled: true, current: idle, next: both),
      isTrue,
    );
    expect(timing.animateTotal, isFalse);
  });

  test(
    'a reset total can bypass the cadence again without waiting five seconds',
    () {
      final timing = OverviewTrafficTiming();
      expect(
        timing.shouldPublish(scheduled: true, current: both, next: idle),
        isTrue,
      );
      expect(
        timing.shouldPublish(scheduled: false, current: idle, next: download),
        isTrue,
      );
    },
  );
}
