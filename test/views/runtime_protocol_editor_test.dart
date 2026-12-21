import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'tools_settings_test.dart' show mountTools;

Future<RuntimeDraft> _mount(
  WidgetTester tester,
  Document input,
  String query, {
  bool dark = false,
  bool blue = false,
  void Function(RuntimeDraft)? prepare,
}) async {
  final draft = RuntimeDraft(
    RuntimeDocument(
      RuntimeInput((source: input, normalized: input), {}, '1/example'),
      input,
      input,
      {},
      false,
      false,
    ),
    const Config(currentProfileId: 1, themeProps: ThemeProps()),
  );
  prepare?.call(draft);
  await mountTools(
    tester,
    width: dark ? 320 : 384,
    dark: dark,
    blue: blue,
    scale: dark ? 1.35 : 1,
    page: RuntimeView(initialQuery: query, preview: RuntimeInspection(draft)),
  );
  return draft;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'credential isolation, backtracking and explicit apply · dark=$dark',
      (tester) async {
        final draft = await _mount(
          tester,
          {
            'proxies': [
              {
                'name': 'example',
                'type': 'socks5',
                'server': '192.0.2.1',
                'port': 443,
                'password': 'SYNTHETIC-MARKER',
                'vendor': {'future': true},
              },
            ],
          },
          'proxies.0.type',
          dark: dark,
        );
        Future<void> choose(String next) async {
          await _tap(tester, _key('protocol-field-type'));
          await _tap(tester, find.byType(DropdownButton<String>));
          await _tap(tester, find.text(next).last);
          await _tap(tester, find.text('确定'));
        }

        await _tap(tester, find.text('socks5').first);
        expect(find.byType(RuntimeProtocolEditor), findsOneWidget);
        expect(find.textContaining('SYNTHETIC-MARKER'), findsNothing);
        await _tap(tester, _key('protocol-field-port'));
        await tester.enterText(find.byType(TextField).last, '8443');
        await _tap(tester, find.text('确定'));
        await choose('http');
        expect(find.textContaining('未迁移字段'), findsOneWidget);
        expect(find.text('8443'), findsNothing);
        expect(find.textContaining('SYNTHETIC-MARKER'), findsNothing);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '完成'))
              .onPressed,
          isNull,
        );
        await choose('socks5');
        expect(find.text('8443'), findsOneWidget);
        expect(draft.dirty, isFalse);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(draft.values, draft.initial);
        await _tap(tester, find.text('socks5').first);
        await choose('http');
        for (final field in {'server': '192.0.2.2', 'port': '8080'}.entries) {
          await _tap(tester, _key('protocol-field-${field.key}'));
          await tester.enterText(find.byType(TextField).last, field.value);
          await _tap(tester, find.text('确定'));
        }
        await _tap(tester, find.text('完成'));
        expect(draft.values['proxies'], [
          {
            'name': 'example',
            'type': 'http',
            'server': '192.0.2.2',
            'port': 8080,
          },
        ]);
        expect(draft.initial['proxies'][0]['password'], 'SYNTHETIC-MARKER');
        await _tap(tester, find.text('http').first);
        await _tap(tester, find.byTooltip('整项恢复跟随'));
        expect(find.textContaining('SYNTHETIC-MARKER'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(draft.values['proxies'][0]['type'], 'http');
        await _tap(tester, find.byTooltip('整项恢复跟随'));
        await _tap(tester, find.text('恢复跟随'));
        expect(draft.values, draft.initial);
        expect(draft.dirty, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('edit nested condition, cancel and commit · dark=$dark', (
      tester,
    ) async {
      const line = 'AND,((NETWORK,TCP),(NOT,((DST-PORT,53)))),DIRECT';
      final draft = await _mount(
        tester,
        {
          'rules': [line, 'MATCH,REJECT'],
        },
        'rules.0',
        dark: dark,
        blue: true,
      );
      await _tap(tester, find.text(line));
      await _tap(tester, find.text('编辑条件'));
      await _tap(tester, _key('runtime-child-1'));
      await _tap(tester, find.text('编辑条件').last);
      await _tap(tester, _key('runtime-child-0'));
      await tester.enterText(_key('runtime-match-0').last, '5353');
      await _tap(tester, find.text('确定').last);
      await _tap(tester, find.text('完成').last);
      await _tap(tester, find.text('确定').last);
      await _tap(tester, find.text('完成').last);
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('确定'));
      expect(draft.values['rules'], [
        line.replaceAll('53', '5353'),
        'MATCH,REJECT',
      ]);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('restoring a newly added item removes only that row', (
    tester,
  ) async {
    final draft = await _mount(
      tester,
      {
        'proxies': [
          {'name': 'keep', 'type': 'direct'},
        ],
      },
      'proxies.1.type',
      prepare: (draft) =>
          draft.update(['proxies', '1'], {'name': 'added', 'type': 'reject'}),
    );
    expect(draft.dirty, isTrue);
    await _tap(tester, find.text('reject').first);
    await _tap(tester, find.byTooltip('整项恢复跟随'));
    expect(find.textContaining('这是新添加的项目，恢复后将移除。'), findsOneWidget);
    await _tap(tester, find.text('恢复跟随'));
    expect(draft.values, draft.initial);
    expect(draft.values['proxies'].single['name'], 'keep');
    expect(draft.dirty, isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets('unsupported expressions remain untouched and clearly disabled', (
    tester,
  ) async {
    const line = 'AND,((FUTURE,x)),DIRECT';
    final draft = await _mount(tester, {
      'rules': [line],
    }, 'rules.0');
    await _tap(tester, find.text(line));
    expect(find.textContaining('暂不支持此表达式'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '确定'))
          .onPressed,
      isNull,
    );
    await _tap(tester, find.text('取消').last);
    expect(draft.dirty, isFalse);
  });
}
