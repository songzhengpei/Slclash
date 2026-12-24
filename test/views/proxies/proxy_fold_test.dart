import 'dart:io';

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
    // Verify the actual state initializes the controller before its first use.
    final source = File('lib/views/proxies/list.dart').readAsStringSync();
    final state = source.indexOf('class _ProxiesListViewState');
    final init = source.indexOf('void initState()', state);
    final end = source.indexOf('\n  }', init);
    expect(source.substring(init, end), contains('ProxyFoldMotion(this)'));
    await tester.pumpWidget(const MaterialApp(home: _EmptyList()));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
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
}
