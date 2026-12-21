import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

String _en(String zh, String en) => en;
String _zh(String zh, String en) => zh;

const _inline = ['proxy-providers', 'lab/a.b', 'payload', '0'];
Document _input(Document row) => {
  'proxy-providers': {
    'lab/a.b': {
      'type': 'inline',
      'payload': [row],
    },
  },
};

RuntimeDraft _draft(Document input) => RuntimeDraft(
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

RuntimeFieldControl _control(Document row, String key, {bool inline = false}) {
  final spec = inline
      ? RuntimeFieldSpec(_input(row), [..._inline, key])
      : RuntimeFieldSpec(
          {
            'proxies': [row],
          },
          ['proxies', '0', key],
        );
  return RuntimeFieldControl(spec, row[key], _en);
}

Finder get _menu => find.byType(DropdownButton<String>);
Finder _label(String label) =>
    find.byWidgetPredicate((w) => w is Text && w.data == label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _private() {
  expect(find.textContaining('PRIVATE_', skipOffstage: false), findsNothing);
  expect(find.bySemanticsLabel(RegExp('PRIVATE_')), findsNothing);
}

void _largeMenu(WidgetTester tester) {
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _readable(WidgetTester tester, String title) {
  final item = find.text(title).last;
  expect(tester.renderObject<RenderParagraph>(item).didExceedMaxLines, isFalse);
  expect(find.bySemanticsLabel(RegExp(RegExp.escape(title))), findsWidgets);
  expect(item.hitTestable(), findsOneWidget);
}

void main() {
  configureAuditFonts();
  for (final (type, field) in [
    ('ss', 'udp-over-tcp-version'),
    ('tuic', 'udp-over-stream-version'),
  ]) {
    test(
      '$type framing keeps weak values and writes changed versions as integers',
      () {
        for (final key in [field, field.replaceAll('-', '_').toUpperCase()]) {
          for (final inline in [true, false]) {
            final row = <String, dynamic>{'type': type};
            final missing = _control(row, key, inline: inline);
            expect(missing.spec.packetVersion, isTrue);
            expect(missing.spec.packetLabel(_zh), '封装版本');
            expect(missing.parse(), 0);
            expect(row.containsKey(key), isFalse);
            for (final raw in [
              0,
              '0',
              2,
              '2',
              '0x2',
              '02',
              99,
              'PRIVATE_OPTION',
              '',
              null,
              true,
              1.5,
            ]) {
              row[key] = raw;
              final control = _control(row, key, inline: inline);
              expect(control.parse(), raw);
              expect(control.error, isNull);
              control.text = '1';
              expect(
                control.parse(),
                isA<int>().having((n) => n, 'version', 1),
              );
              expect(row[key], raw);
            }
          }
        }
      },
    );
  }

  test('encoding aliases are scoped to VMess and VLESS outbound rows', () {
    for (final type in ['vmess', 'vless']) {
      for (final key in ['packet-encoding', 'PACKET_ENCODING']) {
        for (final raw in [
          '',
          'packet',
          'packetaddr',
          'xudp',
          'PRIVATE_ALIAS',
          null,
          12,
          false,
        ]) {
          final row = <String, dynamic>{'type': type, key: raw};
          final control = _control(row, key, inline: true);
          expect(control.spec.packetEncoding, isTrue);
          expect(control.parse(), raw);
          expect(control.error, isNull);
          control.text = 'packetaddr';
          expect(control.parse(), 'packetaddr');
          expect(row[key], raw);
        }
      }
    }
    final row = <String, dynamic>{'type': 'vmess'};
    expect(
      _control({'type': 'ss'}, 'packet-encoding').spec.packetEncoding,
      isFalse,
    );
    expect(_control(row, 'udp-over-tcp-version').spec.packetVersion, isFalse);
    expect(
      RuntimeFieldSpec(_input(row), [
        ..._inline,
        'headers',
        'packet-encoding',
      ]).packetEncoding,
      isFalse,
    );
    expect(
      RuntimeFieldSpec(
        {
          'listeners': [row],
        },
        ['listeners', '0', 'packet-encoding'],
      ).packetEncoding,
      isFalse,
    );
  });

  testWidgets('a quoted version remains quoted until the selection changes', (
    tester,
  ) async {
    const key = 'udp_over_stream_version';
    final control = _control({'type': 'tuic', key: '2'}, key, inline: true);
    await mountTools(
      tester,
      width: 320,
      scale: 1.3,
      locale: const Locale('en', 'US'),
      page: Scaffold(body: StatefulBuilder(builder: control.build)),
    );
    expect(find.text('v2'), findsOneWidget);
    await _tap(tester, _menu);
    expect(find.bySemanticsLabel(RegExp('Default · v1')), findsWidgets);
    await _tap(tester, find.text('Default · v1').last);
    expect(control.parse(), 0);
    await _tap(tester, _menu);
    await _tap(tester, find.text('v2').last);
    expect(control.parse(), '2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('new encoding requires a selection even for Auto', (
    tester,
  ) async {
    final control = _control({'type': 'vmess'}, 'packet-encoding');
    expect(control.ready, isFalse);
    expect(control.parse(), isNull);
    expect(control.error, isNotNull);
    await mountTools(
      tester,
      width: 320,
      scale: 1.3,
      locale: const Locale('en', 'US'),
      page: Scaffold(body: StatefulBuilder(builder: control.build)),
    );
    expect(tester.widget<DropdownButton<String>>(_menu).value, isNull);
    await _tap(tester, _menu);
    expect(find.bySemanticsLabel(RegExp('Auto')), findsWidgets);
    await _tap(tester, find.text('Auto').last);
    expect(control.ready, isTrue);
    expect(control.error, isNull);
    expect(control.parse(), '');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opaque packet flags support retaining, cancelling or replacing',
    (tester) async {
      const key = 'UDP_OVER_TCP';
      final row = <String, dynamic>{
        'type': 'ss',
        'name': 'local',
        'udp': 1,
        'password': 'PRIVATE_PASSWORD',
        key: 'PRIVATE_FLAG',
      };
      for (final value in [1, -1, 0, false, true]) {
        final c = _control({...row, key: value}, key);
        expect(c.flag, value == true || value is int && value != 0);
        expect(c.parse(), value);
      }
      final draft = _draft({
        'proxies': [row],
      });
      await mountTools(
        tester,
        width: 320,
        scale: 1.3,
        locale: const Locale('en', 'US'),
        page: RuntimeView(
          initialQuery: 'proxies.0.UDP_OVER_TCP',
          preview: RuntimeInspection(draft),
        ),
      );
      const path = ['proxies', '0', key];
      final notice = RuntimeFieldSpec(draft.values, path).packetNotice(_en)!;
      expect(find.text(notice), findsWidgets);
      expect(find.text('••••'), findsOneWidget);
      _private();
      await _tap(tester, _label('UDP over TCP'));
      await _tap(tester, _menu);
      _private();
      await _tap(tester, find.text('On').last);
      await _tap(tester, find.text('Close'));
      expect(valueAt(draft.values, path), 'PRIVATE_FLAG');
      expect(draft.dirty, isFalse);
      await _tap(tester, _label('UDP over TCP'));
      expect(find.text('Keep original'), findsOneWidget);
      await _tap(tester, _menu);
      await _tap(tester, find.text('Off').last);
      await _tap(tester, find.text('Apply to draft'));
      expect(valueAt(draft.values, path), isFalse);
      expect(
        valueAt(draft.values, ['proxies', '0', 'password']),
        'PRIVATE_PASSWORD',
      );
      _private();
      expect(tester.takeException(), isNull);
    },
  );

  for (final english in [false, true]) {
    final language = english ? 'en' : 'zh';
    testWidgets(
      'TUIC relay alias preserves unknown values until selected · $language',
      (tester) async {
        _largeMenu(tester);
        const key = 'UDP_RELAY_MODE';
        final draft = _draft(
          _input({
            'type': 'tuic',
            'name': 'local',
            'token': 'PRIVATE_TOKEN',
            key: 'PRIVATE_RELAY',
          }),
        );
        final t = english ? _en : _zh;
        final spec = RuntimeFieldSpec(draft.values, [..._inline, key]);
        final title = t('UDP 转发模式', 'UDP relay mode');
        expect(spec.packetLabel(t), title);
        expect(spec.choices, ['native', 'quic']);
        final native = spec.packetChoiceLabel('native', t)!;
        final quic = spec.packetChoiceLabel('quic', t)!;
        await mountTools(
          tester,
          width: 320,
          scale: 1.3,
          blue: true,
          dark: english,
          locale: english ? const Locale('en', 'US') : const Locale('zh', 'CN'),
          page: RuntimeView(
            initialQuery: title,
            preview: RuntimeInspection(draft),
          ),
        );
        expect(find.text('••••'), findsOneWidget);
        _private();
        await _tap(tester, _label(title));
        expect(find.text(t('保留原值', 'Keep original')), findsOneWidget);
        await _tap(tester, _menu);
        _private();
        _readable(tester, native);
        _readable(tester, quic);
        await captureAudit(tester, 'tuic-relay-$language');
        await _tap(tester, find.text(quic).last);
        await _tap(tester, find.text(t('写入草稿', 'Apply to draft')));
        final row = valueAt(draft.values, _inline) as Map;
        expect(row[key], 'quic');
        expect(row.containsKey('udp-relay-mode'), isFalse);
        expect(row['token'], 'PRIVATE_TOKEN');
        expect(find.text(t('QUIC 单向流', 'QUIC stream')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'search edits an inline alias without exposing its raw value · en=$english',
      (tester) async {
        _largeMenu(tester);
        const key = 'PACKET_ENCODING';
        final input = _input({
          'type': 'vless',
          'name': 'local',
          'uuid': 'PRIVATE_ID',
          'udp': true,
          key: 'PRIVATE_ENCODING',
          'xudp': false,
        });
        final draft = _draft(input);
        final t = english ? _en : _zh;
        final title = t('数据包编码', 'Packet encoding');
        final keep = t('保留原值', 'Keep original');
        final alias = t('PacketAddr（兼容拼写）', 'PacketAddr (alias)');
        await mountTools(
          tester,
          width: 320,
          scale: 1.3,
          dark: !english,
          locale: english ? const Locale('en', 'US') : const Locale('zh', 'CN'),
          page: RuntimeView(
            initialQuery: title,
            preview: RuntimeInspection(draft),
          ),
        );
        _private();
        expect(find.text('••••'), findsOneWidget);
        final spec = RuntimeFieldSpec(draft.values, [..._inline, key]);
        final notice = spec.packetNotice(t)!;
        expect(find.text(notice), findsOneWidget);
        await _tap(tester, _label(title));
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining(notice),
          ),
          findsOneWidget,
        );
        expect(find.text(keep), findsOneWidget);
        await _tap(tester, _menu);
        _private();
        expect(
          tester
              .widget<DropdownButton<String>>(_menu)
              .items!
              .map((v) => v.value),
          isNot(contains('PRIVATE_ENCODING')),
        );
        _readable(tester, alias);
        await captureAudit(tester, 'vless-encoding-$language');
        await _tap(tester, find.text(alias).last);
        await _tap(tester, _menu);
        await _tap(tester, find.text(keep).last);
        await _tap(tester, find.text(t('写入草稿', 'Apply to draft')));
        expect(valueAt(draft.values, [..._inline, key]), 'PRIVATE_ENCODING');
        expect(draft.dirty, isFalse);
        await _tap(tester, _label(title));
        await _tap(tester, _menu);
        await _tap(tester, find.text(alias).last);
        await _tap(tester, find.text(t('写入草稿', 'Apply to draft')));
        final row = valueAt(draft.values, _inline) as Map;
        expect(row[key], 'packet');
        expect(row.containsKey('packet-encoding'), isFalse);
        expect(row['uuid'], 'PRIVATE_ID');
        expect(row['xudp'], isFalse);
        expect(find.text(alias), findsOneWidget);
        _private();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
