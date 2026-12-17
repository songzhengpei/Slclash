import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/views/proxies/list_layout.dart';
import 'package:fl_clash/views/proxies/proxy_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final reduced in [true, false]) {
    testWidgets('locate clamps to viewport, reduced=$reduced', (tester) async {
      final controller = ProxyColumnScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: ListView(
              controller: controller,
              children: const [SizedBox(height: 1600)],
            ),
          ),
        ),
      );
      final target = controller.position.maxScrollExtent;
      scrollToProxyOffset(
        tester.element(find.byType(ListView)),
        controller,
        3000,
      );
      expect(controller.offset, reduced ? target : 0);
      await tester.pumpAndSettle();
      expect(controller.offset, target);
    });
  }

  test(
    'pinned anchor includes top padding, preceding groups and header push-off',
    () {
      double remap(double offset) => proxyPinnedColumnOffset(
        pixels: offset,
        before: [0, 252, 324, 996],
        after: [0, 372, 444, 1656],
        nodeCounts: [5, 0, 20, 0],
        oldColumns: 2,
        columns: 1,
        nodeHeight: 60,
      );
      expect(remap(0), 0);
      expect(remap(12), 12);
      expect(remap(16 + 3 * 60 + 6), 16 + 5 * 60 + 6);
      expect(remap(16 + 252 + 20), 16 + 372 + 20);
      expect(remap(16 + 324 + 6 * 60 - 4), 16 + 444 + 12 * 60 - 4);
    },
  );

  for (final paired in [false, true]) {
    testWidgets(
      'new layout anchors on the first frame, paired children $paired',
      (tester) async {
        final controller = ProxyColumnScrollController();
        addTearDown(controller.dispose);
        Widget page(int columns, {int count = 101}) => MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              SliverToBoxAdapter(
                key: ValueKey(columns),
                child: const SizedBox(height: 16),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 72)),
              ProxySection(
                itemExtent: 60,
                count: proxyRowCount(count, columns),
                semanticOffset: 0,
                revision: (count, columns),
                builder: (_, index) {
                  final first = SizedBox(key: ValueKey(index * columns));
                  if (!paired) return first;
                  return Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: columns == 1 ? 16 : 10,
                    ),
                    child: columns == 1
                        ? first
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: first),
                              Expanded(
                                child: SizedBox(
                                  key: ValueKey(index * columns + 1),
                                ),
                              ),
                            ],
                          ),
                  );
                },
              ),
            ],
          ),
        );
        await tester.pumpWidget(page(2));
        controller.jumpTo(16 + 6 * 60 - 4);
        await tester.pumpAndSettle();
        final node = find.byKey(const ValueKey(12));
        expect(tester.getTopLeft(node).dy, 76);
        for (final columns in [1, 2, 1, 2]) {
          final target = proxyPinnedColumnOffset(
            pixels: controller.offset,
            before: [0],
            after: [0],
            nodeCounts: [101],
            oldColumns: 3 - columns,
            columns: columns,
            nodeHeight: 60,
          );
          controller.anchor(target);
          await tester.pumpWidget(page(columns));
          expect(controller.offset, target);
          expect(tester.getTopLeft(node).dy, 76);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(node).dy, 76);
        }
        controller.jumpTo(800);
        await tester.pumpAndSettle();
        expect(controller.offset, 800);
        controller.anchor(400);
        await tester.pumpWidget(page(1, count: 10));
        expect(controller.offset, controller.position.maxScrollExtent);
        await tester.pumpWidget(page(1, count: 0));
        expect(controller.offset, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('large expanded groups and collapsed groups retain row boundaries', () {
    final layout = ProxyListLayout(
      nodeCounts: [10000, 0, 3],
      headerHeight: 40,
      nodeHeight: 60,
    );
    expect(layout.rowCount, 10006);
    expect(layout.headerOffsets, [0, 600040, 600080]);
    expect(layout.rowAt(0), (groupIndex: 0, proxyIndex: -1));
    expect(layout.rowAt(10000), (groupIndex: 0, proxyIndex: 9999));
    expect(layout.rowAt(10001), (groupIndex: 1, proxyIndex: -1));
    expect(layout.rowAt(10002), (groupIndex: 2, proxyIndex: -1));
    expect(layout.rowAt(10005), (groupIndex: 2, proxyIndex: 2));
    expect(() => layout.rowAt(10006), throwsRangeError);
  });
}
