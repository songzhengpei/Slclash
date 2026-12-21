import 'dart:async';

import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/services/profile_operation.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../tools_settings_test.dart' show mountTools;

const _secret = 'https://example.invalid/?password=PRIVATE_SENTINEL';

Future<CodeLineEditingController> _open(
  WidgetTester tester, {
  required Future<String> Function(String) validate,
  required ValueChanged<String?> returned,
}) async {
  await mountTools(
    tester,
    width: 320,
    scale: 1.25,
    page: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            returned(
              await Navigator.of(context).push<String>(
                MaterialPageRoute(
                  builder: (_) => EditorPage(
                    title: '示例订阅',
                    renewal: true,
                    content: 'mode: rule',
                    validateProfile: validate,
                  ),
                ),
              ),
            );
          },
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  final editor = tester.widget<CodeEditor>(find.byType(CodeEditor));
  expect(editor.readOnly, isFalse);
  final controller = editor.controller!..text = 'mode: direct';
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  test(
    'picker, import, update and export never forward source exceptions',
    () async {
      for (final failure in ProfileFailure.values) {
        expect(await failure.guard(() async => true), isTrue);
        expect(await failure.guard<String?>(() async => null), isNull);
        try {
          await failure.guard<void>(() async => throw Exception(_secret));
          fail('Expected a sanitized error');
        } catch (error, trace) {
          expect(error, same(failure));
          expect('$error $trace', isNot(contains('PRIVATE_SENTINEL')));
        }
      }
    },
  );
  testWidgets('validation cannot pop a newer draft or run twice', (
    tester,
  ) async {
    final first = Completer<String>();
    final requests = <String>[];
    final returned = <String?>[];
    final controller = await _open(
      tester,
      validate: (value) async {
        requests.add(value);
        return requests.length == 1 ? first.future : '';
      },
      returned: returned.add,
    );
    await tester.tap(find.byIcon(SurgeIcons.save));
    await tester.pump();
    controller.text = 'mode: global';
    await tester.pump();
    await tester.tap(find.byIcon(SurgeIcons.save));
    await _back(tester);
    expect(requests, ['mode: direct']);
    first.complete('');
    await tester.pumpAndSettle();
    expect(find.textContaining('校验期间', findRichText: true), findsOneWidget);
    expect(returned, isEmpty);
    await _tap(tester, '确定');
    expect(controller.text, 'mode: global');
    await tester.tap(find.byIcon(SurgeIcons.save));
    await tester.pumpAndSettle();
    expect(requests, ['mode: direct', 'mode: global']);
    expect(returned, ['mode: global']);
  });
  testWidgets('raw validation messages and errors remain private on retry', (
    tester,
  ) async {
    var calls = 0;
    final returned = <String?>[];
    final controller = await _open(
      tester,
      validate: (_) async {
        calls++;
        if (calls == 1) return _secret;
        if (calls == 2) throw Exception(_secret);
        return '';
      },
      returned: returned.add,
    );
    for (int i = 0; i < 2; i++) {
      await tester.tap(find.byIcon(SurgeIcons.save));
      await tester.pumpAndSettle();
      expect(find.textContaining('校验失败', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('PRIVATE_SENTINEL', findRichText: true),
        findsNothing,
      );
      await _tap(tester, '确定');
      expect(returned, isEmpty);
      expect(controller.text, 'mode: direct');
    }
    await _back(tester);
    await _tap(tester, '确定');
    expect(returned, ['mode: direct']);
    expect(calls, 3);
  });
  testWidgets('dirty exit can be dismissed or discarded without validation', (
    tester,
  ) async {
    final returned = <String?>[];
    final controller = await _open(
      tester,
      validate: (_) async => fail('Unexpected validation'),
      returned: returned.add,
    );
    await _back(tester);
    expect(find.text('放弃修改'), findsOneWidget);
    await _back(tester);
    expect(returned, isEmpty);
    expect(controller.text, 'mode: direct');
    await _back(tester);
    await _tap(tester, '放弃修改');
    expect(returned, [null]);
  });
}
