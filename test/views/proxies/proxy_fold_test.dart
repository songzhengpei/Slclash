import 'dart:io';

import 'package:fl_clash/views/proxies/list_layout.dart';
import 'package:fl_clash/views/proxies/proxy_fold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyList extends StatefulWidget {
  const _EmptyList();

  @override
  State<_EmptyList> createState() => _EmptyListState();
}

class _EmptyListState extends State<_EmptyList>
    with SingleTickerProviderStateMixin {
  late final ProxyFoldMotion _fold;

  @override
  void initState() {
    super.initState();
    _fold = ProxyFoldMotion(this);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();

  @override
  void dispose() {
    _fold.dispose();
    super.dispose();
  }
}

void main() {
  testWidgets('an empty proxy list can unmount before the first fold', (
    tester,
  ) async {
    // R30 is compiled out of debug builds. Guard the real initialization site
    // and exercise that lifecycle with the profile controller enabled.
    final source = File('lib/views/proxies/list.dart').readAsStringSync();
    final state = source.indexOf('class _ProxiesListViewState');
    final init = source.indexOf('void initState()', state);
    final end = source.indexOf('\n  }', init);
    expect(source.substring(init, end), contains('ProxyFoldMotion(this)'));
    await tester.pumpWidget(const MaterialApp(home: _EmptyList()));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  test('reveals contribute only complete rows and one partial row', () {
    final layout = ProxyListLayout(
      nodeCounts: [10000, 3, 5, 2],
      headerHeight: 72,
      nodeHeight: 60,
      revealedHeights: {0: 301.5, 1: 0, 2: 600},
    );
    expect(layout.headerOffsets, [0, 373.5, 445.5, 817.5]);
    expect(layout.rowCount, 17);
    expect(layout.rowAt(6), (groupIndex: 0, proxyIndex: 5));
    expect(layout.extentAt(6), 1.5);
    expect(layout.extentAt(7), 72);
    expect(layout.extentAt(8), 72);
    expect(layout.extentAt(13), 60);
    expect(layout.rowAt(14), (groupIndex: 3, proxyIndex: -1));
  });

  testWidgets(
    'interrupted and concurrent folds preserve their current heights',
    (tester) async {
      final motion = ProxyFoldMotion(tester);
      addTearDown(motion.dispose);
      void toggle(String group, bool opening, {bool reduced = false}) =>
          motion.toggle(
            group: group,
            opening: opening,
            extent: 300,
            reduced: reduced,
          );
      toggle('A', true);
      expect(motion.height('A'), 0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final opening = motion.height('A')!;
      expect(opening, inExclusiveRange(0, 300));
      toggle('A', false);
      expect(motion.height('A'), opening);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final closing = motion.height('A')!;
      expect(closing, inExclusiveRange(0, opening));
      toggle('B', false);
      expect(motion.height('A'), closing);
      expect(motion.height('B'), 300);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(motion.height('B'), inExclusiveRange(0, 300));
      expect(motion.height('A'), inExclusiveRange(0, closing));
      toggle('A', true, reduced: true);
      expect(motion.clock.isAnimating, isFalse);
      expect(motion.height('A'), isNull);
      expect(motion.height('B'), isNull);
      toggle('B', true, reduced: true);
      expect(motion.clock.isAnimating, isFalse);
    },
  );

  for (final count in [3, 10000]) {
    testWidgets(
      'folding $count rows clips without resizing or accepting taps',
      (tester) async {
        final motion = ProxyFoldMotion(tester);
        addTearDown(motion.dispose);
        var expanded = false;
        var taps = 0;
        final built = <int>{};
        void toggle() {
          expanded = !expanded;
          motion.toggle(
            group: 'A',
            opening: expanded,
            extent: (count * 60.0).clamp(0.0, 328.0),
            reduced: false,
          );
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 400,
                child: AnimatedBuilder(
                  animation: motion.clock,
                  builder: (_, _) {
                    final height = motion.height('A');
                    final layout = ProxyListLayout(
                      nodeCounts: [expanded || height != null ? count : 0, 0],
                      headerHeight: 72,
                      nodeHeight: 60,
                      revealedHeights: {0: ?height},
                    );
                    return ListView.builder(
                      itemCount: layout.rowCount,
                      itemExtentBuilder: (index, _) => index < layout.rowCount
                          ? layout.extentAt(index)
                          : null,
                      itemBuilder: (_, index) {
                        final row = layout.rowAt(index);
                        if (row.proxyIndex < 0) {
                          return SizedBox(
                            key: ValueKey('header-${row.groupIndex}'),
                          );
                        }
                        built.add(row.proxyIndex);
                        final child = GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => taps++,
                          child: SizedBox(
                            key: ValueKey('node-${row.proxyIndex}'),
                          ),
                        );
                        return height == null
                            ? child
                            : ProxyFoldRow(height: 60, child: child);
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );
        final next = find.byKey(const ValueKey('header-1'));
        final node = find.byKey(const ValueKey('node-0'));
        expect(tester.getTopLeft(next).dy, 72);
        toggle();
        await tester.pump();
        expect(tester.getTopLeft(next).dy, 72);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          expect(
            tester.getTopLeft(next).dy,
            closeTo(72 + motion.height('A')!, 0.01),
          );
          expect(tester.getSize(node).height, 60);
          expect(tester.takeException(), isNull);
        }
        await tester.tapAt(tester.getCenter(node));
        expect(taps, 0);
        await tester.pumpAndSettle();
        expect(built.length, lessThan(20));
        await tester.tapAt(tester.getCenter(node));
        expect(taps, 1);
        toggle();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        expect(
          tester.getTopLeft(next).dy,
          closeTo(72 + motion.height('A')!, 0.01),
        );
        await tester.tapAt(tester.getCenter(node));
        expect(taps, 1);
        await tester.pumpAndSettle();
        expect(node, findsNothing);
        expect(tester.getTopLeft(next).dy, 72);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
