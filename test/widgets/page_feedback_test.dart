import 'dart:async';

import 'package:fl_clash/pages/error.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const message = '配置更新失败，请稍后重试。';
  const action = '查看设置';

  Future<void> mountAction(
    WidgetTester tester, {
    required double width,
    required VoidCallback onPressed,
    double scale = 1,
    String text = message,
    String label = action,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Center(
            child: SizedBox(
              width: width - 24,
              child: SurgeFeedback(
                message: text,
                maxLines: 3,
                action: TextButton(onPressed: onPressed, child: Text(label)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [384.0, 320.0]) {
    testWidgets(
      'feedback aligns action baseline and keeps tap area at $width',
      (tester) async {
        var taps = 0;
        await mountAction(tester, width: width, onPressed: () => taps++);
        double baseline(String value) {
          final box = tester.renderObject<RenderBox>(find.text(value));
          final y = box.getDryBaseline(
            box.constraints,
            TextBaseline.alphabetic,
          )!;
          return box.localToGlobal(Offset(0, y)).dy;
        }

        expect(baseline(message), closeTo(baseline(action), .01));
        final button = tester.getRect(find.byType(TextButton));
        expect(button.height, greaterThanOrEqualTo(kMinInteractiveDimension));
        expect(
          button.left,
          greaterThan(tester.getTopRight(find.text(message)).dx),
        );
        await tester.tapAt(button.topCenter + const Offset(0, 2));
        await tester.pumpAndSettle();
        expect(taps, 1);
      },
    );
  }

  testWidgets('wrapped feedback keeps action centered on the text block', (
    tester,
  ) async {
    const long = '示例订阅更新失败，当前网络连接超时，请检查网络设置后再试。';
    await mountAction(tester, width: 384, text: long, onPressed: () {});
    final body = tester.getRect(find.text(long));
    final label = tester.getRect(find.text(action));
    expect(body.height, greaterThan(label.height * 1.5));
    expect(body.center.dy, closeTo(label.center.dy, .01));
  });

  testWidgets(
    'stacked feedback balances short tails without editing the message',
    (tester) async {
      for (final text in [message, '示例订阅同步失败，请稍后重试。']) {
        await mountAction(
          tester,
          width: 320,
          scale: 1.5,
          text: text,
          onPressed: () {},
        );
        final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
        final lines = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        );
        expect(lines, hasLength(2));
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          lines.last.right - lines.last.left,
          greaterThanOrEqualTo((lines.first.right - lines.first.left) / 2),
        );
        expect(
          tester.getBottomLeft(find.text(text)).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(TextButton)).dy),
        );
      }
    },
  );

  for (final scale in [1.0, 1.5]) {
    testWidgets('long action wraps below feedback at scale $scale', (
      tester,
    ) async {
      const longAction = '查看网络与连接设置';
      var taps = 0;
      await mountAction(
        tester,
        width: 320,
        scale: scale,
        label: longAction,
        onPressed: () => taps++,
      );
      final button = tester.getRect(find.byType(TextButton));
      final surface = tester.getRect(find.byType(SurgeFeedback));
      expect(
        button.top,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text(message)).dy),
      );
      expect(button.right, lessThanOrEqualTo(surface.right));
      expect(button.bottom, lessThanOrEqualTo(surface.bottom));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(longAction));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });
  }

  testWidgets('opaque feedback aligns the icon with one, two and four lines', (
    tester,
  ) async {
    for (final lines in [1, 2, 4]) {
      final message = List.filled(lines, 'Sample').join('\n');
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
            child: Center(
              child: SurgeFeedback(
                message: message,
                tone: SurgeFeedbackTone.error,
              ),
            ),
          ),
        ),
      );
      final box = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(SurgeFeedback),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((box.decoration! as BoxDecoration).color!.a, 1);
      final text = tester.getRect(find.text(message));
      final expected = lines > 2
          ? text.top + text.height / (lines * 2)
          : text.center.dy;
      expect(tester.getCenter(find.byType(SlIcon)).dy, closeTo(expected, 1));
    }
  });
  const page = MaterialApp(
    home: InitErrorScreen(
      renewal: true,
      error: 'private sample',
      stack: StackTrace.empty,
    ),
  );
  testWidgets(
    'waits for clipboard, coalesces taps and keeps failures private',
    (tester) async {
      final result = Completer<void>();
      var writes = 0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method != 'Clipboard.setData') return;
        if (++writes == 1) return result.future;
        throw PlatformException(code: 'private sample');
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(page);
      await tester.tap(find.text('Copy details'));
      await tester.tap(find.text('Copy details'));
      await tester.pump();
      expect(writes, 1);
      expect(find.byType(SurgeFeedback), findsNothing);
      result.complete();
      await tester.pumpAndSettle();
      expect(find.text('Error details copied'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byType(SurgeFeedback)).dy,
        lessThan(tester.getTopLeft(find.text('Copy details')).dy),
      );
      await tester.tap(find.text('Copy details'));
      await tester.pumpAndSettle();
      expect(find.text('Error details copied'), findsNothing);
      expect(find.text('Could not copy details. Try again.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SurgeFeedback),
          matching: find.textContaining('private'),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byType(SurgeFeedback), findsNothing);
    },
  );
  testWidgets('clipboard completion after leaving cannot show feedback', (
    tester,
  ) async {
    final result = Completer<void>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') await result.future;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(page);
    await tester.tap(find.text('Copy details'));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    result.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SurgeFeedback), findsNothing);
  });
}
