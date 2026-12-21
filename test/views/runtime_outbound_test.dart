import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/views/config/runtime_outbound.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:fl_clash/views/profiles/preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../mihomo/outbound_plan_test.dart'
    show minimal, complete, outboundDraft, observed, leaf;
import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  configureAuditFonts();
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
    Future<void> details(String provider) async {
      await tester.longPress(find.text(provider));
      await tester.pumpAndSettle();
      await _tap(tester, '详情');
    }

    await details('local');
    expect(find.textContaining('内核报告 4 条规则'), findsOneWidget);
    expect(find.textContaining('内核报告 0 条规则'), findsNothing);
    await _tap(tester, '取消');
    await details('0');
    expect(find.textContaining('内核报告 0 条规则'), findsOneWidget);
    expect(find.textContaining('内核报告 4 条规则'), findsNothing);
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
          section: RuntimeSection.rules,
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
      await _tap(tester, '流量去向');
      expect(find.textContaining('1 个规则集为空'), findsOneWidget);
      expect(find.textContaining('模式不使用分流规则'), findsOneWidget);
      expect(find.text('未匹配的流量'), findsNothing);
      expect(find.text('选择默认去向'), findsNothing);
      await _tap(tester, '查看详情');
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
              section: RuntimeSection.rules,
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
          expect(find.text('有空规则集'), findsOneWidget);
          await _tap(tester, '流量去向');
          expect(find.textContaining('1 个规则集为空'), findsOneWidget);
          expect(find.text('提供方快照'), findsNothing);
          await _tap(tester, '查看详情');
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
            page: RuntimeView(
              section: RuntimeSection.rules,
              preview: RuntimeInspection(draft),
            ),
          );
          await _tap(tester, '流量去向');
          expect(find.textContaining('预计 · 直连'), findsOneWidget);
          await _tap(tester, '保持原样');
          expect(draft.dirty, isFalse);
          await _tap(tester, '流量去向');
          await _tap(tester, '选择默认去向');
          await _tap(tester, 'North');
          expect(
            find.textContaining('交给「North」', findRichText: true),
            findsOneWidget,
          );
          await _tap(tester, '取消');
          expect(draft.dirty, isFalse);
          await _tap(tester, '选择默认去向');
          await _tap(tester, 'North');
          await _tap(tester, '确认选择');
          expect(draft.values['rules'], ['MATCH,North']);
          expect(draft.document.submitted['rules'], isEmpty);
          expect(draft.dirty, isTrue);
          await _tap(tester, '流量去向');
          expect(find.widgetWithText(FilledButton, '完成'), findsOneWidget);
          expect(find.widgetWithText(TextButton, '移除默认去向'), findsOneWidget);
          await _tap(tester, '移除默认去向');
          expect(
            find.textContaining('保留原有规则', findRichText: true),
            findsOneWidget,
          );
          await _tap(tester, '取消');
          expect(draft.values['rules'], ['MATCH,North']);
          await _tap(tester, '移除默认去向');
          await _tap(tester, '确认选择');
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
          section: RuntimeSection.rules,
          preview: RuntimeInspection(
            draft,
            status: InspectionStatus.received,
            readback: observed,
          ),
        ),
      );
      await _tap(tester, '流量去向');
      expect(find.text('当前模式'), findsOneWidget);
      expect(find.text('未匹配的流量'), findsOneWidget);
      expect(find.text('预计 · Main'), findsOneWidget);
      expect(find.text('已选 Pool'), findsOneWidget);
      expect(find.text('分摊流量'), findsOneWidget);
      expect(find.text('已选订阅节点'), findsOneWidget);
      await captureAudit(tester, 'outbound-zh-384-observed');
      expect(find.textContaining('MATCH'), findsNothing);
      expect(find.textContaining('回读'), findsNothing);
      await _tap(tester, '查看详情');
      expect(find.textContaining('MATCH → Main'), findsOneWidget);
      expect(find.text('选择默认去向'), findsNothing);
      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.textContaining('回读选择 · Pool'), findsOneWidget);
      expect(find.textContaining('回读选择 · 动态成员'), findsOneWidget);
      expect(find.textContaining('load-balance'), findsOneWidget);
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
        section: RuntimeSection.rules,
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
    await _tap(tester, '流量去向');
    expect(find.text('选择默认去向'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.text('选择默认去向'), findsNothing);
    expect(find.textContaining('快照已过期'), findsOneWidget);
    expect(draft.dirty, isFalse);
  });

  testWidgets('no routes do not insert a rule', (tester) async {
    final draft = (await tester.runAsync(() => outboundDraft({})))!;
    await mountTools(
      tester,
      page: RuntimeView(
        section: RuntimeSection.rules,
        preview: RuntimeInspection(draft),
      ),
    );
    await _tap(tester, '流量去向');
    expect(find.text('没有可选节点或策略组'), findsOneWidget);
    expect(find.text('选择默认去向'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(draft.dirty, isFalse);
  });

  testWidgets(
    'active profile preview opens the rules editor without changing the draft',
    (tester) async {
      final draft = (await tester.runAsync(() => outboundDraft(minimal)))!;
      var opened = 0;
      await mountTools(
        tester,
        width: 320,
        page: Scaffold(
          body: RuntimeOutboundRow.preview(
            document: draft.document,
            openRuntime: () => opened++,
          ),
        ),
      );
      await _tap(tester, '流量去向');
      expect(find.text('选择默认去向'), findsNothing);
      expect(opened, 0);
      await _tap(tester, '编辑规则');
      expect(opened, 1);
      expect(draft.dirty, isFalse);
    },
  );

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
      await _tap(tester, '流量去向');
      expect(find.text('预览 · 直连'), findsOneWidget);
      await _tap(tester, '查看详情');
      expect(find.textContaining('订阅未提供规则'), findsOneWidget);
      expect(find.text('选择默认去向'), findsNothing);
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
      expect(find.text('流量去向'), findsNothing);
      expect(
        find.textContaining('PRIVATE_SENTINEL', findRichText: true),
        findsNothing,
      );
      await _tap(tester, '重试');
      expect(calls, 2);
      expect(find.text('流量去向'), findsOneWidget);
      await tester.tap(find.byIcon(SurgeIcons.search));
      await tester.pumpAndSettle();
      expect(find.text('流量去向'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('流量去向'), findsOneWidget);
      expect(draft.dirty, isFalse);
    },
  );

  for (final english in [false, true]) {
    for (final width in [320.0, 384.0]) {
      final name = 'outbound-${english ? 'en' : 'zh'}-${width.toInt()}';
      testWidgets('routing snapshot $name', (tester) async {
        final narrow = width == 320;
        final scale = narrow ? 1.3 : 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final location = english ? 'Singapore 01' : '新加坡 01';
        final auto = english ? 'Fastest' : '自动选择';
        final group = english ? 'Web browsing' : '海外网站';
        final draft = (await tester.runAsync(
          () => outboundDraft({
            'proxies': [
              {...leaf, 'name': location},
            ],
            'proxy-groups': [
              {
                'name': group,
                'type': 'select',
                'proxies': [auto, location, 'DIRECT'],
                'default-selected': auto,
              },
              {
                'name': auto,
                'type': 'url-test',
                'proxies': [location],
                'url': 'https://example.invalid/PRIVATE',
                'interval': 300,
              },
              {
                'name': english ? 'Streaming' : '影音服务',
                'type': 'select',
                'proxies': [location, auto],
                'default-selected': location,
              },
              {
                'name': english ? 'Work' : '办公应用',
                'type': 'select',
                'proxies': ['DIRECT', location],
                'default-selected': 'DIRECT',
              },
            ],
            'rules': ['DOMAIN,example.invalid,DIRECT'],
          }),
        ))!;
        await mountTools(
          tester,
          width: width,
          scale: scale,
          dark: narrow,
          locale: english ? const Locale('en') : const Locale('zh', 'CN'),
          page: RuntimeView(
            section: RuntimeSection.rules,
            preview: RuntimeInspection(draft),
          ),
        );
        await _tap(tester, english ? 'Traffic routing' : '流量去向');
        expect(
          find.text(english ? 'Unmatched traffic' : '未匹配的流量'),
          findsOneWidget,
        );
        expect(
          find.text(english ? 'Expected · Direct' : '预计 · 直连'),
          findsOneWidget,
        );
        expect(
          find.text(english ? 'Default · $auto' : '默认 · $auto'),
          findsOneWidget,
        );
        expect(find.textContaining('MATCH'), findsNothing);
        expect(find.textContaining('PRIVATE'), findsNothing);
        await captureAudit(tester, name);
        await _tap(tester, english ? 'Choose default route' : '选择默认去向');
        expect(find.text(english ? 'Default route' : '选择默认去向'), findsOneWidget);
        expect(find.text(english ? 'Groups' : '策略组'), findsOneWidget);
        expect(find.text(english ? 'Nodes' : '节点'), findsOneWidget);
        await captureAudit(tester, '$name-choose');
        await _tap(tester, group);
        await _tap(tester, english ? 'Confirm selection' : '确认选择');
        expect(draft.values['rules'], [
          'DOMAIN,example.invalid,DIRECT',
          'MATCH,$group',
        ]);
        await _tap(tester, english ? 'Traffic routing' : '流量去向');
        expect(
          find.text(english ? 'Draft · $group' : '草稿 · $group'),
          findsOneWidget,
        );
        expect(find.text(english ? 'Current mode' : '当前模式'), findsNothing);
        expect(
          find.text(english ? 'Remove default route' : '移除默认去向'),
          findsOneWidget,
        );
        expect(
          find.text(english ? 'Go back to review and save.' : '回上页点「查看修改」再保存。'),
          findsOneWidget,
        );
        await captureAudit(tester, '$name-draft');
        await _tap(tester, english ? 'Done' : '完成');
        expect(find.text(english ? 'Review changes' : '查看修改'), findsOneWidget);
        expect(draft.dirty, isTrue);
        expect(draft.document.submitted['rules'], [
          'DOMAIN,example.invalid,DIRECT',
        ]);
        expect(draft.values['rules'], [
          'DOMAIN,example.invalid,DIRECT',
          'MATCH,$group',
        ]);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
