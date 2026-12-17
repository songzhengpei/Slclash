import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/views/proxies/list_layout.dart';
import 'package:fl_clash/views/proxies/proxy_fold.dart';
import 'package:fl_clash/views/proxies/proxy_pair_row.dart';
import 'package:fl_clash/views/proxies/proxy_section.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('column changes keep the same header and top visible pair', () {
    expect(proxyRowCount(10001, 2), 5001);
    expect(proxyRowCount(0, 2), 0);
    expect(proxyRowCount(1, 2), 1);
    expect(proxyRowCount(10000, 2), 5000);
    expect(proxyRowCount(10001, 1), 10001);
    double offset(double value, {bool back = false}) => proxyColumnOffset(
      pixels: value,
      before: [0, back ? 252 : 372],
      after: [0, back ? 372 : 252],
      oldColumns: back ? 2 : 1,
      columns: back ? 1 : 2,
      headerHeight: 72,
      nodeHeight: 60,
    );
    expect(offset(378), 258);
    expect(offset(372 + 72 + 7 * 60 + 12), 252 + 72 + 3 * 60 + 12);
    expect(offset(252 + 72 + 3 * 60 + 12, back: true), 372 + 72 + 6 * 60 + 12);
  });

  testWidgets('odd last pair leaves the second half blank and inert', (
    tester,
  ) async {
    final spec = StaticThemeSpec.values.first;
    int tapped = 0;
    Widget cell(int n) => GestureDetector(
      key: ValueKey(n),
      behavior: HitTestBehavior.opaque,
      onTap: () => tapped = n,
      child: const SizedBox.expand(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: [
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: Center(
          child: SizedBox(
            width: 352,
            height: 120,
            child: Column(
              children: [
                Expanded(
                  child: ProxyPairRow(
                    first: cell(1),
                    second: cell(2),
                    last: false,
                  ),
                ),
                Expanded(child: ProxyPairRow(first: cell(3), last: true)),
              ],
            ),
          ),
        ),
      ),
    );
    for (var i = 1; i <= 3; i++) {
      final finder = find.byKey(ValueKey(i));
      expect(tester.getSize(finder), const Size(176, 60));
      await tester.tap(finder);
      expect(tapped, i);
    }
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey(3))) + const Offset(176, 0),
    );
    expect(tapped, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reuse updates accessibility indices but invalidates changed data',
    (tester) async {
      var builds = 0;
      var snapshot = Object();
      var profile = 1;
      var columns = 1;
      var selected = '';
      Future<void> pump(int offset) {
        final label = '$profile / $columns / ${identityHashCode(snapshot)}';
        return tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                ProxySection(
                  key: const ValueKey('same-name'),
                  itemExtent: 72,
                  count: 1,
                  semanticOffset: offset,
                  revision: (profile, ObjectKey(snapshot), columns),
                  builder: (_, _) {
                    builds++;
                    return GestureDetector(
                      onTap: () => selected = label,
                      child: Text(label),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      }

      await pump(0);
      await pump(0);
      await pump(25);
      expect(builds, 1);
      expect(
        tester.widget<IndexedSemantics>(find.byType(IndexedSemantics)).index,
        25,
      );
      profile++;
      await pump(25);
      expect(builds, 2);
      snapshot = Object();
      await pump(25);
      expect(builds, 3);
      columns = 2;
      await pump(25);
      expect(builds, 4);
      await tester.tap(find.byType(Text));
      expect(selected, '2 / 2 / ${identityHashCode(snapshot)}');
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(25);
      expect(builds, 5);
    },
  );

  for (final nodes in [3, 10001]) {
    testWidgets(
      'section clips $nodes nodes without rebuilding adjacent headers',
      (tester) async {
        final motion = ProxyFoldMotion(tester);
        addTearDown(motion.dispose);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        int taps = 0;
        int headerBuilds = 0;
        final built = <int>[];
        final count = proxyRowCount(nodes, 2);
        final extent = (count * 60.0).clamp(0.0, 328.0);
        Widget sections(bool expanded) => MaterialApp(
          home: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 400,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  ProxySection(
                    itemExtent: 72,
                    count: 1,
                    semanticOffset: 0,
                    builder: (_, _) => const SizedBox(),
                  ),
                  ProxySection(
                    itemExtent: 60,
                    revision: (nodes, 2),
                    count: count,
                    semanticOffset: 1,
                    expanded: expanded,
                    group: 'g',
                    fold: motion,
                    builder: (_, index) {
                      built.add(index);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => taps++,
                        key: ValueKey(index),
                        child: const SizedBox.expand(),
                      );
                    },
                  ),
                  for (var i = 0; i < 120; i++)
                    ProxySection(
                      itemExtent: 72,
                      count: 1,
                      revision: i,
                      semanticOffset: (expanded ? count : 0) + i + 1,
                      builder: (_, _) {
                        if (i == 0) headerBuilds++;
                        return SizedBox(key: ValueKey('next-$i'));
                      },
                    ),
                ],
              ),
            ),
          ),
        );
        motion.toggle(
          group: 'g',
          opening: true,
          extent: extent,
          reduced: false,
        );
        await tester.pumpWidget(sections(true));
        final next = find.byKey(const ValueKey('next-0'));
        expect(tester.getTopLeft(next).dy, 72);
        expect(built.length, lessThanOrEqualTo(1));
        expect(find.byKey(const ValueKey('next-119')), findsNothing);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          expect(
            tester.getTopLeft(next).dy,
            closeTo(72 + motion.height('g')!, 0.01),
          );
          expect(tester.getSize(find.byKey(const ValueKey(0))).height, 60);
          expect(tester.takeException(), isNull);
        }
        expect(headerBuilds, 1);
        await tester.tapAt(const Offset(400, 90));
        expect(taps, 0);
        await tester.pumpAndSettle();
        expect(built.length, built.toSet().length);
        expect(built.length, lessThan(20));
        await tester.tapAt(const Offset(400, 90));
        expect(taps, 1);
        if (nodes > 100) {
          controller.jumpTo(72 + 60 * 4998);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey(5000)), findsOneWidget);
          expect(tester.getTopLeft(next).dy, 180);
          controller.jumpTo(0);
          await tester.pumpAndSettle();
        }
        motion.toggle(
          group: 'g',
          opening: false,
          extent: extent,
          reduced: false,
        );
        final beforeClose = built.length;
        await tester.pumpWidget(sections(false));
        expect(built.length, beforeClose);
        if (nodes == 3) expect(headerBuilds, 1);
        await tester.pump(const Duration(milliseconds: 110));
        expect(
          tester.getTopLeft(next).dy,
          closeTo(72 + motion.height('g')!, 0.01),
        );
        await tester.tapAt(const Offset(400, 90));
        expect(taps, 1);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(next).dy, 72);
        expect(find.byKey(const ValueKey(0)), findsNothing);
        expect(motion.clock.isAnimating, isFalse);
        expect(tester.binding.transientCallbackCount, 0);
        final settledBuilds = (headerBuilds, built.length);
        await tester.pump(const Duration(seconds: 1));
        expect((headerBuilds, built.length), settledBuilds);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
