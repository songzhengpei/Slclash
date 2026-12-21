import 'package:fl_clash/common/measure.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_settings_test.dart' show mountTools;

const original = Rule(id: 11, content: 'first.invalid', ruleTarget: 'DIRECT');

class _RejectedRules extends GlobalRules {
  @override
  Stream<List<Rule>> build() => Stream.value([]);

  int deletes = 0;
  List<Rule>? editSnapshot;
  Rule? edited;

  @override
  Future<void> delAll(Set<int> ids, {required List<Rule> snapshot}) async {
    deletes++;
    throw StateError('simulated rejection');
  }

  @override
  Future<void> put(
    Rule rule, {
    required Rule? previous,
    required List<Rule> snapshot,
  }) async {
    edited = previous;
    editSnapshot = snapshot;
    throw StateError('simulated rejection');
  }
}

Future<_RejectedRules> _open(WidgetTester tester) async {
  final store = _RejectedRules();
  await mountTools(
    tester,
    page: ProviderScope(
      overrides: [globalRulesProvider.overrideWith(() => store)],
      child: const AddedRulesView(),
    ),
  );
  globalState.measure = Measure.of(
    tester.element(find.byType(AddedRulesView)),
    1,
  );
  store.value = [original];
  await tester.pumpAndSettle();
  return store;
}

void _select(WidgetTester tester) {
  if (find.byType(AddedRuleRow).evaluate().isNotEmpty) {
    tester.widget<AddedRuleRow>(find.byType(AddedRuleRow)).onSelect();
  } else {
    tester.widget<RuleItem>(find.byType(RuleItem)).onSelected();
  }
}

Future<void> _confirm(WidgetTester tester) async {
  final action = find.text('删除').evaluate().isNotEmpty
      ? find.text('删除')
      : find.text('确定');
  await tester.tap(action.last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'failed global delete keeps selection and a replacement cannot inherit pending confirmation',
    (tester) async {
      final store = await _open(tester);
      _select(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('删除'));
      await tester.pumpAndSettle();
      await _confirm(tester);
      expect(store.deletes, 1);
      expect(store.value, [original]);
      expect(find.byTooltip('删除'), findsOneWidget);

      await tester.tap(find.byTooltip('删除'));
      await tester.pumpAndSettle();
      final replacement = original.copyWith(content: 'replacement.invalid');
      store.value = [replacement];
      await tester.pumpAndSettle();
      await _confirm(tester);
      expect(store.deletes, 1);
      expect(store.value, [replacement]);
      expect(find.byTooltip('删除'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'global edits submit the opening snapshot, never the stream replacement',
    (tester) async {
      final store = await _open(tester);
      if (find.byType(AddedRuleRow).evaluate().isNotEmpty) {
        tester.widget<AddedRuleRow>(find.byType(AddedRuleRow)).onEdit();
      } else {
        tester.widget<RuleItem>(find.byType(RuleItem)).onEdit(original);
      }
      await tester.pumpAndSettle();
      expect(find.byType(AddOrEditRuleDialog), findsOneWidget);
      expect(find.text('完整域名 · DOMAIN'), findsOneWidget);
      expect(find.text('匹配内容'), findsOneWidget);
      expect(find.text('匹配后使用'), findsWidgets);
      final replacement = original.copyWith(content: 'replacement.invalid');
      store.value = [replacement];
      await tester.pumpAndSettle();
      globalState.navigatorKey.currentState!.pop(
        original.copyWith(ruleTarget: 'REJECT'),
      );
      await tester.pumpAndSettle();
      expect(store.edited, original);
      expect(store.editSnapshot, [original]);
      expect(store.value, [replacement]);
      expect(tester.takeException(), isNull);
    },
  );
}
