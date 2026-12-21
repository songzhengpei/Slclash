import 'dart:async';

import 'package:fl_clash/common/measure.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_settings_test.dart' show mountTools;

void main() {
  testWidgets(
    'A script deletion cannot follow a replacement under the same ID',
    (tester) async {
      final c = await mountTools(tester, page: const ScriptsView());
      final original = Script(
        id: 7,
        label: 'original',
        lastUpdateTime: DateTime(2025),
      );
      final scripts = c.read(scriptsProvider.notifier);
      scripts.value = [original];
      await tester.pumpAndSettle();
      await tester.tap(find.text('original'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('删除'));
      await tester.pumpAndSettle();
      final replacement = original.copyWith(label: 'replacement');
      scripts.value = [replacement];
      await tester.pumpAndSettle();
      final action = find.text('删除').evaluate().isNotEmpty
          ? find.text('删除')
          : find.text('确定');
      await tester.tap(action.last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除'), findsNothing);
      expect(find.text('replacement'), findsOneWidget);
      expect(c.read(scriptsProvider).value, [replacement]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('A pending script load never pushes over another page', (
    tester,
  ) async {
    final pending = Completer<Script?>();
    final c = await mountTools(
      tester,
      page: ProviderScope(
        overrides: [scriptProvider(null).overrideWith((_) => pending.future)],
        child: const ScriptsView(),
      ),
    );
    await tester.tap(find.byTooltip('添加'));
    await tester.pump();
    final nav = globalState.navigatorKey.currentState!;
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('next')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
    expect(find.byType(EditorPage), findsNothing);
    expect(c.read(scriptsProvider).value, isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Rule selection follows unchanged rows only and clears on replacement',
    (tester) async {
      final c = await mountTools(tester, page: const AddedRulesView());
      globalState.measure = Measure.of(
        tester.element(find.byType(AddedRulesView)),
        1,
      );
      const original = Rule(
        id: 11,
        content: 'first.invalid',
        ruleTarget: 'DIRECT',
      );
      final rules = c.read(globalRulesProvider.notifier);
      rules.value = [original];
      await tester.pumpAndSettle();
      if (find.byType(AddedRuleRow).evaluate().isNotEmpty) {
        tester.widget<AddedRuleRow>(find.byType(AddedRuleRow)).onSelect();
      } else {
        tester.widget<RuleItem>(find.byType(RuleItem)).onSelected();
      }
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除'), findsOneWidget);
      rules.value = [
        original,
        original.copyWith(id: 17, content: 'second.invalid'),
      ];
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除'), findsOneWidget);
      rules.value = [original.copyWith(content: 'replacement.invalid')];
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除'), findsNothing);
      expect(find.byTooltip('添加'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Draft reference chooser fits large text and keyboard, cancel does not assign',
    (tester) async {
      final spec = RuntimeFieldSpec(
        {
          'proxy-providers': {
            for (var i = 0; i < 300; i++) 'source-$i': {'type': 'inline'},
          },
          'proxy-groups': [
            {
              'name': 'group',
              'type': 'select',
              'use': ['source-1'],
            },
          ],
        },
        ['proxy-groups', '0', 'use', '0'],
      );
      final control = RuntimeFieldControl(spec, 'source-1', (zh, en) => zh);
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mountTools(
        tester,
        width: 320,
        scale: 1.7,
        page: Scaffold(body: StatefulBuilder(builder: control.build)),
      );
      await tester.tap(find.byTooltip('从草稿选择'));
      await tester.pumpAndSettle();
      final input = find.byType(TextField).last;
      expect(
        tester.widget<TextField>(input).enableIMEPersonalizedLearning,
        isFalse,
      );
      await tester.enterText(input, 'source-298');
      tester.view.viewInsets = const FakeViewPadding(bottom: 440);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final option = find.descendant(
        of: find.byType(ListTile),
        matching: find.text('source-298'),
      );
      expect(option.hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(control.text, 'source-1');
    },
  );
}
