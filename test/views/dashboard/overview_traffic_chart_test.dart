import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/views/dashboard/widgets/overview_traffic_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 37 slots at 8px intervals. The zero lines sit at y=39 and y=45.
const _size = Size(290, 84);
const _peak = Traffic(up: 16384);
const _idle = Traffic();

Future<CustomPainter> _pump(
  WidgetTester tester,
  List<Traffic> samples, {
  bool connected = true,
  bool reduceMotion = true,
}) async {
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Center(
        child: SizedBox.fromSize(
          size: _size,
          child: OverviewTrafficChart(
            samples: samples,
            connected: connected,
            uploadColor: connected
                ? const Color(0xFFFF0000)
                : const Color(0xFF858581),
            downloadColor: connected
                ? const Color(0xFF00FF00)
                : const Color(0xFFA5A5A1),
          ),
        ),
      ),
    ),
  );
  final chart = find.byType(CustomPaint);
  expect(tester.getSize(chart), _size);
  return tester.widget<CustomPaint>(chart).painter!;
}

Future<Uint8List> _pixels(WidgetTester tester, CustomPainter painter) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), _size);
  final picture = recorder.endRecording();
  final data = await tester.runAsync(() async {
    final image = await picture.toImage(
      _size.width.toInt(),
      _size.height.toInt(),
    );
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  picture.dispose();
  return data!;
}

int _alpha(Uint8List data, int x, int y) =>
    data[4 * (y * _size.width.toInt() + x) + 3];

void main() {
  testWidgets('covered charts still consume samples and never replay them', (
    tester,
  ) async {
    final samples = ValueNotifier<List<Traffic>>([_idle, _peak]);
    addTearDown(samples.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Center(
          child: SizedBox.fromSize(
            size: _size,
            child: ValueListenableBuilder(
              valueListenable: samples,
              builder: (_, value, _) => OverviewTrafficChart(
                samples: value,
                connected: true,
                uploadColor: Colors.red,
                downloadColor: Colors.green,
              ),
            ),
          ),
        ),
      ),
    );
    final chart = find.byType(OverviewTrafficChart);
    Future<Uint8List> pixels() => _pixels(
      tester,
      tester
          .widget<CustomPaint>(
            find.descendant(of: chart, matching: find.byType(CustomPaint)),
          )
          .painter!,
    );
    samples.value = [...samples.value, _idle];
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    final middle = await pixels();
    showModalBottomSheet<void>(
      context: tester.element(chart),
      builder: (_) => const SizedBox(height: 100),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(await pixels(), middle);
    for (var i = 0; i < 3; i++) {
      samples.value = [...samples.value, _idle];
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<OverviewTrafficChart>(chart).samples, samples.value);
      expect(tester.hasRunningAnimations, isFalse);
    }
    final latest = await pixels();
    expect(_alpha(latest, 257, 1), greaterThan(120));
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(await pixels(), latest);
    await tester.pumpAndSettle();
    samples.value = [...samples.value, _idle];
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('a 60-sample feed moves a peak to center after 18 seconds', (
    tester,
  ) async {
    var samples = [...List.filled(59, _idle), _peak];
    final first = await _pump(tester, samples, reduceMotion: false);
    // Changes outside the last 37 samples do not affect the scale or motion.
    samples = [
      ...List.filled(23, const Traffic(down: 1 << 28)),
      ...samples.skip(23),
    ];
    final same = await _pump(tester, samples, reduceMotion: false);
    expect(same.shouldRepaint(first), isFalse);
    expect(tester.hasRunningAnimations, isFalse);
    for (var second = 1; second <= 37; second++) {
      samples = [...samples.skip(1), _idle];
      final chart = await _pump(tester, samples, reduceMotion: false);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
      if (second == 18 || second == 36 || second == 37) {
        final image = await _pixels(tester, chart);
        if (second == 18) {
          expect(_alpha(image, _size.width ~/ 2, 1), greaterThan(120));
        } else {
          expect(_alpha(image, 1, 1), second == 36 ? greaterThan(120) : 0);
        }
      }
    }
    expect(samples, contains(_peak));
    expect(overviewTrafficHeights(samples), everyElement(Offset.zero));
    await _pump(tester, List.filled(37, _idle), reduceMotion: false);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a steady rise stays linear between interior samples', (
    tester,
  ) async {
    // Square-root scaling gives heights 0, 1/4, 1/2, 3/4 and 1.
    final samples = [for (var i = 0; i <= 4; i++) Traffic(up: i * i * 1024)];
    final pixels = await _pixels(tester, await _pump(tester, samples));
    for (var x = 265; x < 281; x++) {
      final y = (39 - (x + .5 - 257) * 38 / 32).floor();
      expect(_alpha(pixels, x, y), greaterThan(140), reason: 'x=$x');
    }
  });

  testWidgets('consecutive zeros preserve the short peak width on scroll', (
    tester,
  ) async {
    for (final upload in [true, false]) {
      for (final otherRate in [0, 4096]) {
        final peak = upload
            ? const Traffic(up: 4096)
            : const Traffic(down: 4096);
        final zero = upload ? Traffic(down: otherRate) : Traffic(up: otherRate);
        final samples = [_idle, peak, zero, zero];
        final before = await _pixels(
          tester,
          await _pump(tester, samples, reduceMotion: false),
        );
        // The peak at x=273 must be back at zero by x=281, even when
        // the opposite direction has two identical positive samples.
        final middle = upload ? 29 : 54;
        expect(_alpha(before, 277, middle), greaterThan(0));
        expect(_alpha(before, 281, middle), 0);
        final painter = await _pump(tester, [
          ...samples,
          zero,
        ], reduceMotion: false);
        expect(tester.hasRunningAnimations, isTrue);
        await tester.pumpAndSettle();
        final after = await _pixels(tester, painter);
        for (var x = 265; x <= 288; x++) {
          for (var y = 5; y <= 24; y++) {
            final row = 42 + (upload ? -y : y);
            // Subpixel antialiasing rounds independently after translation.
            expect(
              _alpha(after, x - 8, row),
              closeTo(_alpha(before, x, row), 2),
            );
          }
        }
      }
    }
  });

  testWidgets('a full window scrolls old peaks out and rescales downloads', (
    tester,
  ) async {
    final samples = [
      const Traffic(down: 65536),
      ...List.filled(35, _idle),
      const Traffic(down: 16384),
    ];
    final before = await _pixels(
      tester,
      await _pump(tester, samples, reduceMotion: false),
    );
    expect(_alpha(before, 1, 82), greaterThan(120));
    expect(_alpha(before, 288, 63), greaterThan(120));
    final next = await _pump(tester, [
      ...samples.skip(1),
      _idle,
    ], reduceMotion: false);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    final middle = await _pixels(tester, next);
    expect(middle, isNot(before));
    await tester.pumpAndSettle();
    final after = await _pixels(tester, next);
    expect(after, isNot(middle));
    expect(_alpha(after, 1, 82), 0);
    expect(_alpha(after, 281, 82), greaterThan(120));
    expect(_alpha(after, 281, 65), greaterThan(0));
    expect(_alpha(after, 281, 20), 0);
    expect(tester.hasRunningAnimations, isFalse);
  });

  test(
    'shared power-of-two ceiling retains absolute zeros and smaller rates',
    () {
      expect(overviewTrafficHeights([]), isEmpty);
      expect(
        overviewTrafficHeights(const [
          Traffic(up: 4096, down: 1024),
          Traffic(up: 4096),
          _idle,
        ]),
        const [Offset(.5, .25), Offset(.5, 0), Offset.zero],
      );
      expect(
        overviewTrafficHeights(const [Traffic(down: 32769), _peak, _idle])[1],
        const Offset(.5, 0),
      );
      expect(
        overviewTrafficHeights(const [Traffic(up: -1, down: double.nan)]),
        [Offset.zero],
      );
      final window = overviewTrafficHeights([
        const Traffic(down: 1 << 28),
        _peak,
        ...List.filled(36, _idle),
      ]);
      expect(window, hasLength(37));
      expect(window.first, const Offset(1, 0));
      expect(window.last, Offset.zero);
    },
  );

  for (final connected in [true, false]) {
    testWidgets('only two fading baselines when idle, connected=$connected', (
      tester,
    ) async {
      final empty = await _pixels(
        tester,
        await _pump(tester, [], connected: connected),
      );
      for (final y in [39, 45]) {
        final center = _alpha(empty, 150, y);
        expect(center, greaterThan(_alpha(empty, 1, y)));
        expect(center, greaterThan(_alpha(empty, 288, y)));
        final index = (y * _size.width.toInt() + 150) * 4;
        final red = empty[index];
        final green = empty[index + 1];
        if (connected) {
          expect(red, y == 39 ? center : 0);
          expect(green, y == 45 ? center : 0);
        } else {
          expect(red, green);
        }
      }
      for (var y = 0; y < _size.height; y++) {
        if (![38, 39, 44, 45].contains(y)) expect(_alpha(empty, 150, y), 0);
      }
      await _pump(tester, [_peak, _peak]);
      final quiet = await _pump(
        tester,
        connected ? List.filled(60, _idle) : [_peak, _peak],
        connected: connected,
      );
      expect(await _pixels(tester, quiet), empty);
      expect(find.byType(Text), findsNothing);
    });
  }

  testWidgets(
    'the newest sample enters smoothly and settles before the next tick',
    (tester) async {
      await _pump(tester, [_idle, _idle], reduceMotion: false);
      final chart = await _pump(tester, [
        _idle,
        _idle,
        _peak,
      ], reduceMotion: false);
      final first = await _pixels(tester, chart);
      expect(_alpha(first, 289, 1), 0);
      expect(_alpha(first, 289, 20), 0);
      await tester.pump(const Duration(milliseconds: 325));
      final mid = await _pixels(tester, chart);
      expect(_alpha(mid, 288, 20), greaterThan(0));
      expect(_alpha(mid, 288, 1), 0);
      await tester.pump(const Duration(milliseconds: 326));
      expect(tester.hasRunningAnimations, isFalse);
      final arrived = await _pixels(tester, chart);
      expect(_alpha(arrived, 288, 1), greaterThan(100));
      final next = await _pump(tester, [
        _idle,
        _idle,
        _peak,
        _idle,
      ], reduceMotion: false);
      await tester.pumpAndSettle();
      final stopped = await _pixels(tester, next);
      expect(_alpha(stopped, 281, 1), greaterThan(100));
      expect(_alpha(stopped, 288, 1), 0);
    },
  );

  testWidgets('equal positive samples occupy separate seconds', (tester) async {
    final data = await _pixels(
      tester,
      await _pump(tester, [_peak, _peak, _peak]),
    );
    for (var x = 273; x <= 288; x++) {
      expect(_alpha(data, x, 1), greaterThan(120));
    }
    expect(_alpha(data, 269, 1), 0);
  });

  testWidgets('a single measurement is a right-aligned dot without a wedge', (
    tester,
  ) async {
    final pixels = await _pixels(tester, await _pump(tester, [_peak]));
    expect(_alpha(pixels, 288, 1), greaterThan(0));
    expect(_alpha(pixels, 285, 1), 0);
    expect(_alpha(pixels, 288, 15), 0);
    expect(_alpha(pixels, 288, 80), 0);
  });

  testWidgets(
    'a constant upload followed by two zeros closes at its own baseline',
    (tester) async {
      const samples = [_peak, _peak, _idle, _idle, _peak];
      final fill = await _pixels(tester, await _pump(tester, samples));
      // First peak starts at x=257. An implicit diagonal close would drop this pixel.
      expect(_alpha(fill, 260, 24), greaterThan(0));
      expect(_alpha(fill, 260, 24), lessThan(_alpha(fill, 260, 10)));
      expect(_alpha(fill, 260, 1), greaterThan(120));
      expect(_alpha(fill, 252, 1), 0);
      expect(_alpha(fill, 277, 24), 0);
      expect(_alpha(fill, 288, 24), greaterThan(0));
      for (var y = 46; y < _size.height; y++) {
        expect(_alpha(fill, 260, y), 0);
      }
    },
  );

  testWidgets(
    'mirrored segments stay inside sample bounds and keep the center gap clear',
    (tester) async {
      final pixels = await _pixels(
        tester,
        await _pump(tester, const [
          _idle,
          Traffic(up: 4096, down: 4096),
          _idle,
        ]),
      );
      expect(_alpha(pixels, 281, 20), greaterThan(120));
      expect(_alpha(pixels, 281, 63), greaterThan(120));
      for (var x = 0; x < _size.width; x++) {
        for (final y in [18, 40, 41, 42, 43, 65]) {
          expect(_alpha(pixels, x, y), 0);
        }
      }
    },
  );

  testWidgets(
    'motion only follows new samples, reduced motion snaps and identical data stays still',
    (tester) async {
      final first = await _pump(tester, [_idle, _peak], reduceMotion: false);
      final same = await _pump(tester, [_idle, _peak], reduceMotion: false);
      expect(same.shouldRepaint(first), isFalse);
      expect(tester.hasRunningAnimations, isFalse);
      const history = [_idle, _peak, _idle];
      final sliding = await _pump(tester, history, reduceMotion: false);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(milliseconds: 80));
      final middle = await _pixels(tester, sliding);
      final snapped = await _pixels(tester, await _pump(tester, history));
      expect(tester.hasRunningAnimations, isFalse);
      expect(middle, isNot(snapped));
      expect(_alpha(snapped, 281, 1), greaterThan(120));
      await _pump(tester, [...history, _idle]);
      expect(tester.hasRunningAnimations, isFalse);
      await _pump(tester, List.filled(60, _idle), reduceMotion: false);
      await _pump(tester, List.filled(60, _idle), reduceMotion: false);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );
}
