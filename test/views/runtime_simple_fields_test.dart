import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

Finder _label(String title) =>
    find.byWidgetPredicate((w) => w is Text && w.data == title);
Finder _inside(Finder item) =>
    find.descendant(of: find.byType(AlertDialog), matching: item);
Finder _action(String name) => find.byKey(ValueKey('runtime-field-$name'));
Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<RuntimeDraft> _mount(
  WidgetTester tester,
  String query, {
  bool dark = false,
  bool english = false,
  Document store = const {},
  Document extra = const {},
  bool stale = false,
  bool global = false,
  RuntimeSection? section,
  bool? live,
}) async {
  final input = <String, dynamic>{
    'ipv6': false,
    'dns': {'enable': true, 'ipv6': true},
    'mixed-port': 7890,
    'allow-lan': false,
    'mode': 'rule',
    'secret': 'PRIVATE_TOKEN',
    'tun': {'enable': false},
    ...extra,
  };
  final doc = RuntimeDocument(
    RuntimeInput((source: input, normalized: input), store, '1/example'),
    input,
    input,
    {},
    true,
    false,
  );
  final draft = RuntimeDraft(
    doc,
    Config(
      currentProfileId: 1,
      themeProps: const ThemeProps(),
      runtimeOverrides: store,
    ),
  );
  if (global) draft.switchScope(true);
  tester.platformDispatcher.textScaleFactorTestValue = dark ? 1.3 : 1;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await mountTools(
    tester,
    width: dark ? 320 : 384,
    scale: dark ? 1.3 : 1,
    dark: dark,
    locale: english ? const Locale('en', 'US') : const Locale('zh', 'CN'),
    page: RuntimeView(
      initialQuery: query,
      section: section,
      preview: RuntimeInspection(
        draft,
        profileName: english ? 'Example' : '示例订阅',
        status: stale
            ? InspectionStatus.stale
            : live != null
            ? InspectionStatus.received
            : InspectionStatus.preview,
        sampledAt: live == null ? null : DateTime.now(),
        readback: {
          if (live != null) 'live': {'ipv6': live},
        },
      ),
    ),
  );
  return draft;
}

void main() {
  configureAuditFonts();
  for (final dark in [false, true]) {
    final size = dark ? '320-dark' : '384-light';
    testWidgets('IPv6 stays simple while retaining details and reset · $size', (
      tester,
    ) async {
      final draft = await _mount(tester, 'ipv6', dark: dark, stale: true);
      final row = _label('IPv6');
      expect(row, findsOneWidget);
      expect(_label('ipv6'), findsNothing);
      await _tap(tester, row);
      final toggle = find.byType(SwitchListTile);
      expect(toggle, findsOneWidget);
      expect(_inside(_label('允许 IPv6 连接')), findsOneWidget);
      for (final word in [
        '内核',
        '预计',
        '草稿',
        '设置值',
        '快照',
        '订阅',
        '固定',
        '关闭',
        'ipv6',
      ]) {
        expect(_inside(find.textContaining(word)), findsNothing, reason: word);
      }
      await captureAudit(tester, 'ipv6-$size');
      await _tap(tester, toggle);
      await _tap(tester, _action('details'));
      expect(_inside(_label('ipv6')), findsOneWidget);
      expect(_inside(find.text('暂时无法确认当前状态')), findsOneWidget);
      expect(_inside(find.text('已保存设置 · 关闭')), findsOneWidget);
      expect(_inside(find.textContaining('预计提交')), findsNothing);
      expect(_inside(find.textContaining('其他来源（')), findsOneWidget);
      expect(_inside(find.textContaining('订阅源值')), findsOneWidget);
      expect(_action('pin'), findsOneWidget);
      await captureAudit(tester, 'details-$size');
      await _tap(tester, _action('details'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await _tap(tester, find.text('取消'));
      expect(draft.dirty, isFalse);
      await _tap(tester, row);
      await _tap(tester, toggle);
      await _tap(tester, _action('confirm'));
      expect(draft.values['ipv6'], isTrue);
      await _tap(tester, row);
      expect(_action('reset'), findsOneWidget);
      await captureAudit(tester, 'restore-$size');
      await _tap(tester, _action('reset'));
      expect(draft.values['ipv6'], isFalse);
      expect(draft.dirty, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'stale observations cannot replace the request or an in-progress toggle',
    (tester) async {
      final draft = await _mount(
        tester,
        'ipv6',
        english: true,
        dark: true,
        live: true,
      );
      expect(find.textContaining('In use · On'), findsOneWidget);
      await _tap(tester, _label('IPv6'));
      final toggle = find.byType(SwitchListTile);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await captureAudit(tester, 'ipv6-320-en');
      await _tap(tester, toggle);
      await _tap(tester, _action('details'));
      expect(_inside(find.textContaining('Live   On')), findsWidgets);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(
        _inside(find.textContaining('Current status is unavailable')),
        findsOneWidget,
      );
      expect(_inside(find.textContaining('Live   On')), findsNothing);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await _tap(tester, find.text('Cancel'));
      expect(draft.dirty, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pinning stays explicit and confirming without edits leaves it intact',
    (tester) async {
      final draft = await _mount(tester, 'mixed-port');
      final row = _label('混合端口');
      await _tap(tester, row);
      expect(_action('pin'), findsNothing);
      await captureAudit(tester, 'mixed-port');
      await _tap(tester, _action('details'));
      await _tap(tester, _action('pin'));
      expect(draft.isPinned(['mixed-port']), isTrue);
      await _tap(tester, row);
      await _tap(tester, _action('confirm'));
      expect(draft.isPinned(['mixed-port']), isTrue);
      await _tap(tester, row);
      await _tap(tester, _action('reset'));
      expect(draft.isPinned(['mixed-port']), isFalse);
      expect(draft.dirty, isFalse);
    },
  );

  testWidgets(
    'only explicit confirmation removes a value and secrets stay hidden',
    (tester) async {
      final draft = await _mount(tester, 'secret', dark: true);
      final row = _label('控制器密钥');
      for (final confirm in [false, true]) {
        await _tap(tester, row);
        expect(
          tester.widget<TextField>(_inside(find.byType(TextField))).obscureText,
          isTrue,
        );
        await _tap(tester, _action('details'));
        expect(
          find.byWidgetPredicate(
            (w) => w is Text && (w.data ?? '').contains('PRIVATE_'),
          ),
          findsNothing,
        );
        expect(find.bySemanticsLabel(RegExp('PRIVATE_')), findsNothing);
        await _tap(tester, _action('delete'));
        expect(find.textContaining('PRIVATE_'), findsNothing);
        await _tap(tester, find.text(confirm ? '删除' : '取消'));
        expect(draft.values.containsKey('secret'), !confirm);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('global defaults never show profile runtime evidence', (
    tester,
  ) async {
    await _mount(tester, 'ipv6', global: true, live: true);
    final row = find.byKey(const ValueKey('runtime-field-["ipv6"]'));
    expect(
      find.descendant(of: row, matching: find.textContaining('运行中')),
      findsNothing,
    );
    await _tap(tester, row);
    await _tap(tester, _action('details'));
    expect(_inside(find.textContaining('所有订阅 · 关闭')), findsOneWidget);
    for (final label in ['内核运行', '内核解析', '预计提交', '含本订阅覆写', '上次提交']) {
      expect(_inside(find.textContaining(label)), findsNothing);
    }
    await _tap(tester, find.text('取消'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('managed settings stay read only in details', (tester) async {
    final draft = await _mount(tester, 'tun.enable');
    await _tap(tester, _label('启用虚拟网卡'));
    expect(find.byType(SwitchListTile), findsNothing);
    await _tap(tester, _action('details'));
    for (final action in ['confirm', 'pin', 'reset', 'delete']) {
      expect(_action(action), findsNothing);
    }
    await _tap(tester, _inside(find.text('关闭')));
    expect(draft.dirty, isFalse);
  });

  testWidgets('a local change can resume following the global value', (
    tester,
  ) async {
    final draft = await _mount(
      tester,
      'ipv6',
      store: const {
        'global': {
          '["ipv6"]': {'set': true},
        },
        '1/example': {
          '["ipv6"]': {'set': false},
        },
      },
    );
    await _tap(tester, _label('IPv6'));
    expect(find.text('跟随所有订阅设置 · 开启'), findsOneWidget);
    await _tap(tester, _action('reset'));
    expect(draft.values['ipv6'], isTrue);
    expect(draft.dirty, isTrue);
  });

  testWidgets('the DNS category and legacy page hide technical paths', (
    tester,
  ) async {
    await _mount(tester, '', section: RuntimeSection.dns, dark: true);
    expect(_label('启用 DNS'), findsOneWidget);
    expect(_label('IPv6 地址解析'), findsOneWidget);
    expect(_label('DNS IPv6'), findsNothing);
    expect(find.textContaining('dns.'), findsNothing);
    expect(find.byKey(const ValueKey('runtime-dns-details')), findsNothing);
    await _tap(tester, _label('IPv6 地址解析'));
    expect(find.textContaining('请先开启 IPv6'), findsOneWidget);
    await captureAudit(tester, 'dns-ipv6-320-dark');
    await _tap(tester, find.text('取消'));
  });

  for (final global in [false, true]) {
    testWidgets(
      'DNS observation is available on demand in the profile only · global=$global',
      (tester) async {
        await _mount(tester, 'dns', global: global);
        await _tap(tester, find.byKey(const ValueKey('runtime-field-["dns"]')));
        expect(_label('dns'), findsNothing);
        expect(_label('启用 DNS'), findsOneWidget);
        expect(find.textContaining('VPN IPv6'), findsNothing);
        final details = find.byKey(const ValueKey('runtime-dns-details'));
        expect(details, global ? findsNothing : findsOneWidget);
        if (!global) {
          await captureAudit(tester, 'dns-nested');
          await _tap(tester, details);
          expect(find.textContaining('VPN IPv6'), findsWidgets);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'negative flags name the actual action and keep the wire direction',
    (tester) async {
      final draft = await _mount(
        tester,
        'disable-keep-alive',
        extra: {'disable-keep-alive': false},
      );
      await _tap(tester, _label('TCP 保活'));
      expect(_inside(find.text('禁用保活')), findsOneWidget);
      expect(_inside(find.text('启用')), findsNothing);
      expect(_inside(find.textContaining('Android 始终关闭')), findsOneWidget);
      await _tap(tester, find.byType(SwitchListTile));
      await _tap(tester, _action('confirm'));
      expect(draft.values['disable-keep-alive'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unset negative switches describe the resulting state', (
    tester,
  ) async {
    final draft = await _mount(tester, 'disable-keep-alive');
    await _tap(tester, _label('TCP 保活'));
    expect(tester.widget<FilledButton>(_action('confirm')).onPressed, isNull);
    await _tap(tester, find.byType(DropdownButton<bool>));
    await _tap(tester, find.text('禁用').last);
    await _tap(tester, _action('confirm'));
    expect(draft.values['disable-keep-alive'], isTrue);
  });

  testWidgets('translated menu options write the original mode key', (
    tester,
  ) async {
    final draft = await _mount(tester, 'mode', dark: true);
    expect(
      tester.renderObject<RenderParagraph>(_label('按规则分流')).didExceedMaxLines,
      isFalse,
    );
    await _tap(tester, find.byKey(const ValueKey('runtime-field-["mode"]')));
    await _tap(tester, find.byType(DropdownButton<String>));
    expect(find.text('按规则分流'), findsWidgets);
    expect(
      tester
          .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
          .borderRadius,
      BorderRadius.circular(16),
    );
    expect(
      find.ancestor(
        of: find.text('按规则分流').last,
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.selected == true,
        ),
      ),
      findsWidgets,
    );
    await captureAudit(tester, 'mode-menu-320-dark');
    await _tap(tester, find.text('全部直连').last);
    await _tap(tester, _action('confirm'));
    expect(draft.values['mode'], 'direct');
    expect(tester.takeException(), isNull);
  });

  testWidgets('English uses singular and plural for list and map counts', (
    tester,
  ) async {
    await _mount(
      tester,
      'group',
      english: true,
      extra: {
        'group-a': ['a'],
        'group-b': {'a': true, 'b': false},
      },
    );
    expect(find.text('1 item'), findsOneWidget);
    expect(find.text('1 items'), findsNothing);
    expect(find.text('2 items'), findsOneWidget);
  });

  testWidgets('new settings stay local until the second step is confirmed', (
    tester,
  ) async {
    final draft = await _mount(tester, 'ipv6');
    for (final apply in [false, true]) {
      await _tap(tester, find.byTooltip('添加字段'));
      await tester.enterText(_inside(find.byType(TextField)), 'ipv6');
      await _tap(tester, find.text('下一步'));
      expect(find.text('此字段已存在'), findsOneWidget);
      await tester.enterText(_inside(find.byType(TextField)), 'custom');
      await _tap(tester, find.text('下一步'));
      expect(_action('details'), findsNothing);
      await tester.enterText(_inside(find.byType(TextField)), 'sample');
      await _tap(tester, apply ? _action('confirm') : find.text('取消'));
      expect(draft.values.containsKey('custom'), apply);
    }
    expect(draft.values['custom'], 'sample');
  });

  testWidgets('masked headers omit private keys in row identifiers', (
    tester,
  ) async {
    final draft = await _mount(
      tester,
      'proxies.0.headers',
      extra: {
        'proxies': [
          {
            'type': 'http',
            'name': 'sample',
            'headers': {'PRIVATE_HEADER': 'PRIVATE_VALUE'},
          },
        ],
      },
    );
    await _tap(
      tester,
      find.byKey(const ValueKey('runtime-field-["proxies","0","headers"]')),
    );
    final row = find.byKey(
      const ValueKey('runtime-field-["proxies","0","headers","#1"]'),
    );
    expect(row, findsOneWidget);
    expect(find.textContaining('PRIVATE_'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('PRIVATE_')), findsNothing);
    expect(draft.dirty, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
