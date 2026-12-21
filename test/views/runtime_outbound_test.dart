import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:fl_clash/views/profiles/preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../mihomo/outbound_plan_test.dart'
    show minimal, complete, outboundDraft, observed;
import 'tools_settings_test.dart' show mountTools;

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('provider row shows its own count and expires', (tester) async {
    final draft = (await tester.runAsync(
      () => outboundDraft({
        ...complete,
        'rule-providers': {
          'local': {
            'type': 'inline',
            'behavior': 'domain',
            'payload': ['test.invalid'],
          },
          '0': {'type': 'inline', 'behavior': 'domain', 'payload': []},
        },
      }),
    ))!;
    await mountTools(
      tester,
      width: 320,
      scale: 1.3,
      dark: true,
      page: RuntimeView(
        initialFields: true,
        initialQuery: 'rule-providers',
        preview: RuntimeInspection(
          draft,
          status: InspectionStatus.received,
          sampledAt: DateTime.now(),
          readback: const {
            ...observed,
            'ruleProviderSizes': [0, 4],
            'proxyProviderSizes': [12],
          },
        ),
      ),
    );
    await _tap(tester, '规则提供方');
    expect(find.textContaining('内核报告 4 条规则'), findsOneWidget);
    expect(find.textContaining('内核报告 0 条规则'), findsOneWidget);
    expect(find.textContaining('12 个节点'), findsNothing);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.textContaining('内核报告 4 条规则'), findsNothing);
    expect(find.textContaining('内核报告 0 条规则'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final mode in ['global', 'direct']) {
    testWidgets('zero count with $mode does not claim rule fallback', (
      tester,
    ) async {
      final draft = (await tester.runAsync(
        () => outboundDraft({...complete, 'mode': mode}),
      ))!;
      await mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(
            draft,
            status: InspectionStatus.received,
            readback: {
              'live': {'mode': mode},
              'ruleProviderSizes': [0],
            },
          ),
        ),
      );
      await _tap(tester, '预计出站');
      expect(find.textContaining('内核报告 1 个规则集为 0 条'), findsOneWidget);
      expect(find.textContaining('引用空集时'), findsNothing);
    });
  }
  for (final blue in [true, false]) {
    for (final dark in [true, false]) {
      testWidgets(
        'empty provider counts and expiry at 320dp blue=$blue dark=$dark',
        (tester) async {
          final draft = (await tester.runAsync(() => outboundDraft(complete)))!;
          await mountTools(
            tester,
            width: 320,
            scale: 1.3,
            dark: dark,
            blue: blue,
            page: RuntimeView(
              preview: RuntimeInspection(
                draft,
                status: InspectionStatus.received,
                sampledAt: DateTime.now(),
                readback: const {
                  ...observed,
                  'ruleProviderSizes': [0],
                  'proxyProviderSizes': [12],
                },
              ),
            ),
          );
          expect(find.text('规则集计数为 0'), findsOneWidget);
          await _tap(tester, '预计出站');
          expect(find.textContaining('内核报告 1 个规则集为 0 条'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('提供方快照'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('内核报告 0 条规则'), findsOneWidget);
          expect(find.textContaining('载入 12 个节点'), findsOneWidget);
          expect(find.textContaining('PRIVATE'), findsNothing);
          await tester.pump(const Duration(seconds: 31));
          await tester.pumpAndSettle();
          expect(find.textContaining('快照已过期'), findsOneWidget);
          expect(find.textContaining('内核报告 0 条规则'), findsNothing);
          expect(tester.takeException(), isNull);
          expect(draft.dirty, isFalse);
        },
      );
    }
  }

  for (final blue in [true, false]) {
    for (final dark in [true, false]) {
      testWidgets(
        '320 dp chooser preserves original and changes only a confirmed draft blue=$blue dark=$dark',
        (tester) async {
          final draft = (await tester.runAsync(() => outboundDraft(minimal)))!;
          await mountTools(
            tester,
            width: 320,
            scale: 1.25,
            dark: dark,
            blue: blue,
            page: RuntimeView(preview: RuntimeInspection(draft)),
          );
          await _tap(tester, '预计出站');
          expect(find.textContaining('普通请求将直连'), findsOneWidget);
          await _tap(tester, '保持原样');
          expect(draft.dirty, isFalse);
          await _tap(tester, '预计出站');
          await _tap(tester, '选择默认出站');
          await _tap(tester, 'North');
          expect(
            find.textContaining('MATCH,North', findRichText: true),
            findsOneWidget,
          );
          await _tap(tester, '取消');
          expect(draft.dirty, isFalse);
          await _tap(tester, '选择默认出站');
          await _tap(tester, 'North');
          await _tap(tester, '写入草稿');
          expect(draft.values['rules'], ['MATCH,North']);
          expect(draft.document.submitted['rules'], isEmpty);
          expect(find.text('查看修改'), findsOneWidget);
          await _tap(tester, '草稿出站');
          await _tap(tester, '恢复跟随规则');
          await _tap(tester, '写入草稿');
          expect(draft.dirty, isFalse);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'complete subscription renders only matching group observations',
    (tester) async {
      final draft = (await tester.runAsync(() => outboundDraft(complete)))!;
      await mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(
            draft,
            status: InspectionStatus.received,
            readback: observed,
          ),
        ),
      );
      await _tap(tester, '预计出站');
      expect(find.textContaining('MATCH → Main'), findsOneWidget);
      expect(find.text('选择默认出站'), findsNothing);
      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.textContaining('回读选择 · Pool'), findsOneWidget);
      expect(find.textContaining('回读选择 · 动态成员'), findsOneWidget);
      expect(find.textContaining('负载均衡'), findsOneWidget);
      expect(find.textContaining('PRIVATE'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft.dirty, isFalse);
    },
  );

  testWidgets('expired readback withdraws controls while details are open', (
    tester,
  ) async {
    final draft = (await tester.runAsync(() => outboundDraft(minimal)))!;
    await mountTools(
      tester,
      page: RuntimeView(
        preview: RuntimeInspection(
          draft,
          sampledAt: DateTime.now(),
          status: InspectionStatus.received,
          readback: const {
            'live': {'mode': 'rule'},
          },
        ),
      ),
    );
    await _tap(tester, '预计出站');
    expect(find.text('选择默认出站'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.text('选择默认出站'), findsNothing);
    expect(find.textContaining('快照已过期'), findsOneWidget);
    expect(draft.dirty, isFalse);
  });

  testWidgets('no routes do not insert a rule', (tester) async {
    final draft = (await tester.runAsync(() => outboundDraft({})))!;
    await mountTools(
      tester,
      page: RuntimeView(preview: RuntimeInspection(draft)),
    );
    await _tap(tester, '预计出站');
    expect(find.text('没有可选出站'), findsOneWidget);
    expect(find.text('选择默认出站'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(draft.dirty, isFalse);
  });

  testWidgets(
    'read-only profile preview and YAML share one generation and one source',
    (tester) async {
      final draft = (await tester.runAsync(() => outboundDraft(minimal)))!;
      var count = 0;
      await mountTools(
        tester,
        page: PreviewProfileView(
          profile: const Profile(
            id: 42,
            label: 'Preview',
            autoUpdateDuration: Duration.zero,
          ),
          previewStyle: true,
          ensureCoreReady: () async => true,
          generatePreview: (id) async {
            count++;
            return (yaml: 'mode: rule\nrules: []', document: draft.document);
          },
        ),
      );
      expect(
        tester.widget<CodeEditor>(find.byType(CodeEditor)).readOnly,
        isTrue,
      );
      await _tap(tester, '合成预览');
      expect(find.textContaining('订阅未提供规则'), findsOneWidget);
      expect(find.text('选择默认出站'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(count, 1);
      expect(draft.dirty, isFalse);
    },
  );
  testWidgets(
    'failed projection has no stale outbound row and retries privately',
    (tester) async {
      final draft = (await tester.runAsync(() => outboundDraft(minimal)))!;
      var calls = 0;
      await mountTools(
        tester,
        page: PreviewProfileView(
          profile: const Profile(
            id: 42,
            label: 'Preview',
            autoUpdateDuration: Duration.zero,
          ),
          previewStyle: true,
          ensureCoreReady: () async => true,
          generatePreview: (_) async {
            if (++calls == 1) throw StateError('PRIVATE_SENTINEL');
            return (yaml: 'mode: rule\nrules: []', document: draft.document);
          },
        ),
      );
      expect(find.text('合成预览'), findsNothing);
      expect(
        find.textContaining('PRIVATE_SENTINEL', findRichText: true),
        findsNothing,
      );
      await _tap(tester, '重试');
      expect(calls, 2);
      expect(find.text('合成预览'), findsOneWidget);
      await tester.tap(find.byIcon(SurgeIcons.search));
      await tester.pumpAndSettle();
      expect(find.text('合成预览'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('合成预览'), findsOneWidget);
      expect(draft.dirty, isFalse);
    },
  );
}
