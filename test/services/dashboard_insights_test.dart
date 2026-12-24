import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/providers/dashboard_insights.dart';
import 'package:fl_clash/services/dashboard_archive.dart' show DashboardLedger;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Go memory and service RSS degrade independently', () {
    for (final missing in [null, 0, -1, 'bad']) {
      final sample = DashboardInsights.decode({
        'connections': 0,
        'memoryBytes': missing,
        'processRssBytes': 1 << 33,
      }, 'runtime')!;
      expect(sample.memoryBytes, isNull);
      expect(sample.processRssBytes, 1 << 33);
      expect(
        DashboardInsights.decode({
          'connections': 1,
          'processRssBytes': missing,
        }, 'runtime')!.processRssBytes,
        isNull,
      );
    }
    final legacy = DashboardInsights.decode({
      'connections': 1,
      'memoryBytes': 8400,
    }, 'runtime')!;
    expect(legacy.memoryBytes, 8400);
    expect(legacy.processRssBytes, isNull);
  });

  test(
    'D02 unrelated IPC fields are ignored, malformed counts do not invent protocol splits',
    () {
      expect(DashboardInsights.decode({}, 'runtime'), isNull);
      final reading = DashboardInsights.decode({
        'connections': 4,
        'tcp': 3,
        'udp': 3,
        'memoryBytes': -1,
        'rules': {'domain': 1, 'ip': 2, 'other': -1},
      }, 'runtime rules')!;
      expect(
        (
          reading.tcp,
          reading.udp,
          reading.connections,
          reading.memoryBytes,
          reading.rules,
        ),
        (0, 0, 4, null, null),
      );
      final complete = DashboardInsights.decode({
        'connections': 4,
        'tcp': 1,
        'udp': 2,
        'memoryBytes': 8400,
        'rules': {'domain': 1, 'ip': 2, 'other': 7},
        'ranking': [
          {'name': 'n', 'bytes': 120},
          {'bytes': 44},
        ],
      }, 'runtime ranking rules')!;
      expect(
        (
          complete.connections,
          complete.tcp,
          complete.udp,
          complete.memoryBytes,
        ),
        (4, 1, 2, 8400),
      );
      expect(complete.rules, (domain: 1, ip: 2, other: 7));
      expect(complete.ranking, [(name: 'n', bytes: 120)]);
    },
  );
  test(
    'health counts only current runtime leaves and separates stale records from failures',
    () {
      MediaCheckCacheEntry entry(String name, int age, int samples) {
        final at = DateTime.now()
            .subtract(Duration(days: age))
            .millisecondsSinceEpoch;
        return MediaCheckCacheEntry(
          key: name,
          profileId: 1,
          profileLabel: 'local',
          proxyName: name,
          modeTimes: {'health': at},
          samples: List.generate(
            samples,
            (i) => MediaHealthSample(
              checkedAt: at - i,
              delay: 32,
              green: true,
              chatGPT: false,
            ),
          ),
        );
      }

      final cache = MediaCheckCache(
        entries: {
          'a': entry('a', 1, 5),
          'b': entry('b', 8, 5),
          'c': entry('c', 1, 1),
          'outside': entry('outside', 1, 5),
        },
      );
      expect(summarizeDashboardHealth(['a', 'a', 'b', 'c', 'd'], cache), (
        passed: 1,
        failed: 1,
        untested: 1,
        expired: 1,
      ));
    },
  );

  final start = DateTime(2026, 12, 17, 9);
  late DashboardLedger book;
  setUp(() => book = DashboardLedger());
  void sample(
    int up,
    int down, {
    bool only = true,
    DateTime? now,
    DateTime? begun,
  }) {
    book.observe(
      onlyProxy: only,
      start: begun ?? start,
      now: now ?? start.add(const Duration(minutes: 1)),
      up: up,
      down: down,
    );
  }

  test(
    'scope changes, process restart and pause do not double count cumulative bytes',
    () {
      sample(10, 15);
      sample(100, 110, only: false);
      sample(12, 22);
      book = DashboardLedger.restore(book.encode());
      expect(book.read(true, start).last, isNull);
      sample(12, 22);
      sample(102, 120, only: false);
      expect(book.read(true, start).usage, [
        null,
        null,
        null,
        null,
        null,
        null,
        34,
      ]);
      expect(book.read(false, start).usage.last, 222);
      expect(book.stop(), isTrue);
      expect(book.stop(), isFalse);
      final restored = DashboardLedger.restore(book.encode());
      expect(restored.read(true, start).last, (
        start: start,
        end: start.add(const Duration(minutes: 1)),
        up: 12,
        down: 22,
      ));
      expect(restored.read(false, start).last?.down, 120);
    },
  );
  test(
    'counter reset and a new native session retain distinct daily totals',
    () {
      sample(11, 19);
      sample(2, 3);
      expect(book.read(true, start).usage.last, 35);
      book.stop();
      final next = start.add(const Duration(hours: 1));
      sample(2, 4, begun: next, now: next);
      expect(book.read(true, start).last?.up, 13);
      expect(book.read(true, start).usage.last, 41);
      book.stop();
      expect(book.read(true, start).last?.up, 2);
    },
  );
  test('midnight interval is not fabricated, earlier dates age out', () {
    sample(10, 10);
    final tomorrow = start.add(const Duration(days: 1));
    sample(20, 80, now: tomorrow);
    expect(book.read(true, tomorrow).usage.last, isNull);
    sample(22, 83, now: tomorrow.add(const Duration(seconds: 1)));
    expect(book.read(true, tomorrow).usage, [
      null,
      null,
      null,
      null,
      null,
      20,
      5,
    ]);
    book.stop();
    expect(book.read(true, tomorrow).last?.down, 83);
    expect(
      book
          .read(true, tomorrow.add(const Duration(days: 7)))
          .usage
          .every((day) => day == null),
      isTrue,
    );
  });
  test(
    'unobserved replacement and invalid serialized state are not confirmed stops',
    () {
      book = DashboardLedger.restore('broken');
      sample(1, 2);
      sample(3, 4, begun: start.add(const Duration(seconds: 1)));
      expect(book.read(true, start).last, isNull);
      expect(book.read(true, start).usage.last, 10);
    },
  );
}
