import 'package:fl_clash/widgets/builder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('hidden, covered and muted clocks stop until visible again', (
    tester,
  ) async {
    var calls = 0;
    var value = 'before';
    var enabled = true;
    var motion = true;
    late StateSetter change;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            change = setState;
            return TickerMode(
              enabled: motion,
              child: TickBuilder(
                enabled: enabled,
                duration: const Duration(minutes: 1),
                shouldTick: () {
                  calls++;
                  return false;
                },
                builder: (_, tick) => Text('$value $tick'),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 1);
    expect(find.text('before 0'), findsOneWidget);
    change(() => enabled = false);
    await tester.pump();
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 1);
    value = 'after';
    change(() => enabled = true);
    await tester.pump();
    expect(find.text('after 0'), findsOneWidget);
    change(() => motion = false);
    await tester.pump();
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 1);
    change(() => motion = true);
    await tester.pump();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Text('covered')));
    await tester.pumpAndSettle();
    value = 'resumed';
    await tester.pump(const Duration(minutes: 2));
    expect(calls, 1);
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.text('resumed 0'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 2);
  });

  testWidgets('TickBuilder rebuilds on the configured interval', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TickBuilder(
          duration: const Duration(seconds: 1),
          builder: (_, tick) => Text('tick: $tick'),
        ),
      ),
    );

    expect(find.text('tick: 0'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('tick: 1'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('tick: 2'), findsOneWidget);
  });
}
