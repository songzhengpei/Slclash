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

const _server = {'name': 'sample', 'server': '192.0.2.10', 'port': 443};
const _id = 'd7dcb6ab-548a-4522-afc3-41f1c347fe23';
const _vmess = {
  ..._server,
  'type': 'vmess',
  'uuid': _id,
  'alterId': 0,
  'cipher': 'auto',
  'tls': true,
  'network': 'ws',
  'udp': true,
  'packet-encoding': 'xudp',
};
const _vless = {
  ..._server,
  'type': 'vless',
  'uuid': _id,
  'tls': true,
  'network': 'ws',
  'udp': false,
  'packet-addr': true,
};
const _ss = {
  ..._server,
  'type': 'ss',
  'cipher': 'aes-128-gcm',
  'password': 'PRIVATE_PW',
  'tfo': true,
  'udp': true,
  'udp-over-tcp': true,
};
const _tuic = {
  ..._server,
  'type': 'tuic',
  'token': 'PRIVATE_TOKEN',
  'alpn': ['h3'],
  'udp-over-stream': false,
  'udp-relay-mode': 'quic',
};

Future<void> _tap(WidgetTester tester, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<RuntimeDraft> _open(
  WidgetTester tester,
  Document row, {
  bool english = false,
  double width = 320,
  bool dark = true,
  Document? providerOverride,
}) async {
  final input = <String, dynamic>{
    if (providerOverride == null)
      'proxies': [row]
    else
      'proxy-providers': {
        'local': {
          'type': 'inline',
          'override': providerOverride,
          'payload': [row],
        },
      },
  };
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
  tester.platformDispatcher.textScaleFactorTestValue = width == 320 ? 1.3 : 1;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await mountTools(
    tester,
    width: width,
    locale: english ? const Locale('en') : const Locale('zh', 'CN'),
    scale: width == 320 ? 1.3 : 1,
    dark: dark,
    page: RuntimeView(
      initialQuery: providerOverride == null
          ? 'proxies.0.type'
          : 'proxy-providers.local.payload.0.type',
      preview: RuntimeInspection(draft),
    ),
  );
  await _tap(tester, find.text(row['type'] as String).first);
  expect(find.byType(RuntimeProtocolEditor), findsOneWidget);
  return draft;
}

Finder _field(String key) => find.byKey(ValueKey('protocol-field-$key'));

Finder get _scroll => find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

Future<void> _top(WidgetTester tester) async {
  tester.state<ScrollableState>(_scroll).position.jumpTo(0);
  await tester.pumpAndSettle();
}

Future<void> _showField(WidgetTester tester, String key) async {
  final target = _field(key);
  if (target.hitTestable().evaluate().isEmpty) {
    await _top(tester);
    await tester.scrollUntilVisible(target, 260, scrollable: _scroll);
    await tester.pumpAndSettle();
  }
}

Future<void> _openField(WidgetTester tester, String key) async {
  await _showField(tester, key);
  await _tap(tester, _field(key));
}

Future<void> _toggle(
  WidgetTester tester,
  String key, {
  bool english = false,
}) async {
  await _openField(tester, key);
  await _tap(tester, find.byType(SwitchListTile));
  await _tap(tester, find.text(english ? 'Done' : '确定').last);
}

Future<void> _select(
  WidgetTester tester,
  String key,
  String next, {
  bool english = false,
}) async {
  await _openField(tester, key);
  final dropdown = find.byType(DropdownButton<String>);
  final items = tester.widget<DropdownButton<String>>(dropdown).items!;
  final item = items.singleWhere((item) => item.value == next);
  await _tap(tester, dropdown);
  await _tap(tester, find.text((item.child as Text).data!).last);
  await _tap(tester, find.text(english ? 'Done' : '确定').last);
}

Finder _apply({bool english = false}) =>
    find.widgetWithText(FilledButton, english ? 'Apply to draft' : '写入草稿');

bool _ready(WidgetTester tester, {bool english = false}) =>
    tester.widget<FilledButton>(_apply(english: english)).onPressed != null;

Document _row(WidgetTester tester) => tester
    .widget<RuntimeProtocolEditor>(find.byType(RuntimeProtocolEditor))
    .model
    .row;

void _checkPrivateRelay(WidgetTester tester, String expected) {
  expect(find.textContaining('PRIVATE_', skipOffstage: false), findsNothing);
  final spoken = [
    for (final node in tester.semantics.simulatedAccessibilityTraversal()) ...[
      node.label,
      node.value,
      node.hint,
      node.tooltip,
      node.increasedValue,
      node.decreasedValue,
    ],
  ].join('\n');
  expect(spoken, contains(expected));
  expect(spoken, isNot(contains('PRIVATE_')));
}

void _checkRelaySummary(
  WidgetTester tester,
  String key, {
  bool english = false,
}) {
  final summary = find.descendant(
    of: _field(key),
    matching: find.text(english ? 'QUIC stream' : '单向流'),
  );
  expect(summary, findsOneWidget);
  // Ahem gives every Latin letter a full em. Check English line wrapping
  // with the same proportional font used for the screenshot comparison.
  if (!english || const String.fromEnvironment('READINGS_FONT').isNotEmpty) {
    expect(
      tester.renderObject<RenderParagraph>(summary).didExceedMaxLines,
      isFalse,
    );
  }
}

void main() {
  configureAuditFonts();

  for (final data in <Document>[_vmess, _vless, _ss, _tuic]) {
    for (final width in [320.0, 384.0]) {
      final name = "${data['type']}-${width.toInt()}";
      testWidgets('packet layout $name', (tester) async {
        final draft = await _open(
          tester,
          data,
          width: width,
          dark: width == 320,
        );
        expect(_row(tester), data);
        expect(find.text('必填项'), findsOneWidget);
        expect(_ready(tester), isTrue);
        final context = tester.element(find.byType(RuntimeProtocolEditor));
        expect(
          MediaQuery.textScalerOf(context).scale(10),
          width == 320 ? 13 : 10,
        );
        expect(find.textContaining('PRIVATE_'), findsNothing);
        expect(find.textContaining(_id), findsNothing);
        await captureAudit(tester, '$name-top');
        final anchor = switch (data['type']) {
          'tuic' => 'port',
          'ss' => 'cipher',
          _ => 'uuid',
        };
        await Scrollable.ensureVisible(tester.element(_field(anchor)));
        await tester.pumpAndSettle();
        expect(find.textContaining('PRIVATE_'), findsNothing);
        expect(find.textContaining(_id), findsNothing);
        final heading = find.text('UDP 传输');
        expect(heading, findsOneWidget);
        final fields = {
          if (data.containsKey('uuid')) 'uuid': 'UUID',
          if (data.containsKey('cipher')) 'cipher': '加密方式',
          if (data.containsKey('alterId')) 'alterId': '额外 ID 数',
          if (data['type'] == 'tuic') ...{
            'udp-over-stream': 'UoS 封装',
            'udp-relay-mode': 'UDP 转发模式',
          },
        };
        for (final entry in fields.entries) {
          expect(
            find.descendant(
              of: _field(entry.key),
              matching: find.text(entry.value),
            ),
            findsOneWidget,
          );
        }
        if (data['type'] == 'tuic') {
          expect(find.text('预计每包使用一条 QUIC 单向流。'), findsOneWidget);
          _checkRelaySummary(tester, 'udp-relay-mode');
          expect(
            tester.getTopLeft(find.text('身份验证')).dy,
            lessThan(tester.getTopLeft(heading).dy),
          );
          expect(_field('token'), findsOneWidget);
          expect(_field('udp-over-stream'), findsOneWidget);
        } else {
          expect(_field('udp'), findsOneWidget);
        }
        await captureAudit(tester, name);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(draft.dirty, isFalse);
        expect(draft.values['proxies'], [data]);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'Changing protocol rebuilds groups and restores the original draft',
    (tester) async {
      final draft = await _open(tester, _vmess, dark: false);
      await _select(tester, 'type', 'http');
      expect(find.text('身份验证'), findsOneWidget);
      expect(find.text('UDP 传输'), findsNothing);
      expect(_field('packet-encoding'), findsNothing);
      expect(_ready(tester), isFalse);
      await _select(tester, 'type', 'vmess');
      expect(find.text('身份验证'), findsNothing);
      expect(find.text('UDP 传输'), findsOneWidget);
      expect(_row(tester), _vmess);
      expect(_ready(tester), isTrue);
      expect(draft.dirty, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'VMess switches encoding and leaves the parent unchanged after cancel',
    (tester) async {
      final draft = await _open(tester, _vmess);
      await _select(tester, 'packet-encoding', 'packetaddr');
      expect(_row(tester), {..._vmess, 'packet-encoding': 'packetaddr'});
      await _toggle(tester, 'udp');
      expect(find.textContaining('未开启 UDP'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft.dirty, isFalse);
      expect(draft.values['proxies'], [_vmess]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'VLESS saves explicit automatic encoding with a pre-existing flag',
    (tester) async {
      final draft = await _open(tester, _vless, english: true);
      expect(find.text('UDP transport'), findsOneWidget);
      expect(find.textContaining('UDP is off'), findsWidgets);
      await _toggle(tester, 'udp', english: true);
      await _select(tester, 'packet-encoding', '', english: true);
      expect(_ready(tester, english: true), isTrue);
      expect(draft.dirty, isFalse);
      await _tap(tester, _apply(english: true));
      expect(draft.values['proxies'], [
        {..._vless, 'udp': true, 'packet-encoding': ''},
      ]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'An unrecognized encoding retains its alias and stays hidden during unrelated edits',
    (tester) async {
      const key = 'PACKET_ENCODING';
      final source = {..._vless, key: 'PRIVATE_EXTENSION'};
      final draft = await _open(tester, source);
      await _showField(tester, key);
      expect(_field('packet-encoding'), findsNothing);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await _openField(tester, key);
      expect(find.text('保留原值'), findsOneWidget);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await _tap(tester, find.text('确定'));
      await _toggle(tester, 'udp');
      await _tap(tester, _apply());
      expect(draft.values['proxies'], [
        {...source, 'udp': true},
      ]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'SS hides a version suggestion but retains an explicit version when off',
    (tester) async {
      final draft = await _open(tester, _ss);
      const version = 'udp-over-tcp-version';
      await _toggle(tester, 'udp-over-tcp');
      expect(_field(version), findsNothing);
      await _toggle(tester, 'udp-over-tcp');
      await _select(tester, version, '1');
      expect(_row(tester)[version], 1);
      await _toggle(tester, 'udp-over-tcp');
      await _showField(tester, version);
      expect(_field(version).hitTestable(), findsOneWidget);
      await _tap(tester, _apply());
      expect(draft.values['proxies'], [
        {..._ss, 'udp-over-tcp': false, version: 1},
      ]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'SS provider override enables version editing without copying flags into the row',
    (tester) async {
      final source = {..._ss, 'udp-over-tcp': false};
      const overrides = {'udp-over-tcp': true};
      final draft = await _open(tester, source, providerOverride: overrides);
      expect(find.textContaining('提供方覆写'), findsWidgets);
      await _select(tester, 'udp-over-tcp-version', '2');
      await _top(tester);
      expect(find.textContaining('UDP over TCP v2'), findsWidgets);
      await _tap(tester, _apply());
      expect(draft.values['proxy-providers']['local'], {
        'type': 'inline',
        'override': overrides,
        'payload': [
          {...source, 'udp-over-tcp-version': 2},
        ],
      });
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'TUIC stream hides only unconfigured relay mode and coexists with auth',
    (tester) async {
      final source = {..._tuic}..remove('udp-relay-mode');
      final draft = await _open(tester, source, english: true);
      const version = 'udp-over-stream-version';
      expect(find.text('Authentication'), findsOneWidget);
      await _showField(tester, 'udp-relay-mode');
      expect(_field(version), findsNothing);
      await _toggle(tester, 'udp-over-stream', english: true);
      expect(_field('udp-relay-mode'), findsNothing);
      await _select(tester, version, '2', english: true);
      await _toggle(tester, 'udp-over-stream', english: true);
      await _showField(tester, 'udp-relay-mode');
      expect(_field(version), findsOneWidget);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await _tap(tester, _apply(english: true));
      expect(draft.values['proxies'], [
        {...source, version: 2},
      ]);
      expect(tester.takeException(), isNull);
    },
  );
  for (final english in [false, true]) {
    testWidgets(
      'TUIC protocol page masks unknown relay aliases through the sheet and menu · ${english ? 'en' : 'zh'}',
      (tester) async {
        const key = 'UDP_RELAY_MODE';
        final source = {..._tuic, key: 'PRIVATE_ALIAS'}
          ..remove('udp-relay-mode');
        final draft = await _open(
          tester,
          source,
          english: english,
          dark: !english,
        );
        final title = english ? 'UDP relay mode' : 'UDP 转发模式';
        final keep = english ? 'Keep original' : '保留原值';
        final quic = english ? 'One QUIC stream per packet' : '每包一条 QUIC 单向流';
        final native = english ? 'QUIC datagrams' : 'QUIC 数据报';
        await _showField(tester, key);
        expect(_field('udp-relay-mode'), findsNothing);
        expect(
          find.descendant(of: _field(key), matching: find.text('••••')),
          findsOneWidget,
        );
        _checkPrivateRelay(tester, title);
        await _openField(tester, key);
        expect(find.text(keep), findsOneWidget);
        _checkPrivateRelay(tester, keep);
        final dropdown = find.byType(DropdownButton<String>);
        await _tap(tester, dropdown);
        _checkPrivateRelay(tester, native);
        expect(find.text(quic).last.hitTestable(), findsOneWidget);
        await _tap(tester, find.text(quic).last);
        _checkPrivateRelay(tester, quic);
        await _tap(tester, find.text(english ? 'Done' : '确定').last);
        await _showField(tester, key);
        _checkPrivateRelay(tester, title);
        _checkRelaySummary(tester, key, english: english);
        expect(_row(tester), {...source, key: 'quic'});
        expect(draft.dirty, isFalse);
        await _tap(tester, _apply(english: english));
        expect(draft.values['proxies'], [
          {...source, key: 'quic'},
        ]);
        expect(draft.initial['proxies'], [source]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('TUIC preserves explicit relay mode when switching to stream', (
    tester,
  ) async {
    final draft = await _open(tester, _tuic, dark: false);
    await _toggle(tester, 'udp-over-stream');
    await _showField(tester, 'udp-relay-mode');
    expect(_field('udp-relay-mode').hitTestable(), findsOneWidget);
    await _tap(tester, _apply());
    expect(draft.values['proxies'], [
      {..._tuic, 'udp-over-stream': true},
    ]);
    expect(tester.takeException(), isNull);
  });
}
