import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'tools_settings_test.dart' show mountTools;

const _server = {'name': 'sample', 'server': '192.0.2.10', 'port': 443};
const _login = {'username': 'PRIVATE_LOGIN', 'password': 'PRIVATE_PW'};
final _ssh = {..._server, 'type': 'ssh', 'port': 22, 'tfo': true, ..._login};
const _socks = {..._server, 'type': 'socks5', 'udp': true, 'tls': false};
const _http = {
  ..._server,
  'type': 'http',
  'tls': true,
  'sni': 'test.invalid',
  ..._login,
};
const _relay = {..._server, 'type': 'gost-relay', 'udp': true, 'mux': true};
const _trust = {
  ..._server,
  'type': 'trusttunnel',
  'alpn': ['http/1.1'],
  ..._login,
};
const _ambiguous = {
  ..._server,
  'type': 'tuic',
  'TOKEN': 'PRIVATE_FIRST',
  'Token': 'PRIVATE_SECOND',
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
}) async {
  final input = <String, dynamic>{
    'proxies': [row],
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
      initialQuery: 'proxies.0.type',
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

Future<void> _type(
  WidgetTester tester,
  String text, {
  bool english = false,
  bool secret = true,
}) async {
  final input = find.byType(TextField).last;
  if (secret) expect(tester.widget<TextField>(input).obscureText, isTrue);
  await tester.enterText(input, text);
  await tester.pumpAndSettle();
  await _tap(tester, find.text(english ? 'Done' : '确定').last);
  expect(find.textContaining('PRIVATE_'), findsNothing);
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

Finder _apply({bool english = false}) =>
    find.widgetWithText(FilledButton, english ? 'Apply to draft' : '写入草稿');

bool _ready(WidgetTester tester, {bool english = false}) =>
    tester.widget<FilledButton>(_apply(english: english)).onPressed != null;

Document _row(WidgetTester tester) => tester
    .widget<RuntimeProtocolEditor>(find.byType(RuntimeProtocolEditor))
    .model
    .row;

void main() {
  configureAuditFonts();
  for (final data in <Document>[
    _ssh,
    _socks,
    _http,
    _relay,
    _trust,
    _ambiguous,
  ]) {
    for (final width in [320.0, 384.0]) {
      final name = "${data['type']}-${width.toInt()}";
      testWidgets('account layout $name', (tester) async {
        final draft = await _open(
          tester,
          data,
          width: width,
          dark: width == 320,
        );
        expect(find.textContaining('PRIVATE_'), findsNothing);
        expect(find.text('必填项'), findsOneWidget);
        expect(find.text('身份验证'), findsOneWidget);
        expect(_row(tester), data);
        final context = tester.element(find.byType(RuntimeProtocolEditor));
        expect(
          MediaQuery.textScalerOf(context).scale(10),
          width == 320 ? 13 : 10,
        );
        if (data['type'] == 'tuic') {
          expect(find.textContaining('请在 YAML 中核对'), findsOneWidget);
          expect(find.textContaining('不能包含空值'), findsNothing);
          expect(_ready(tester), isFalse);
        }
        if (data['type'] == 'trusttunnel') {
          expect(find.textContaining('ALPN 列表'), findsOneWidget);
          expect(_ready(tester), isFalse);
        }
        expect(tester.takeException(), isNull);
        await captureAudit(tester, name);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(draft.dirty, isFalse);
        expect(draft.values['proxies'], [data]);
      });
    }
  }
  testWidgets(
    'SSH shows passphrase on demand and cancels locally edited keys',
    (tester) async {
      final draft = await _open(tester, _ssh);
      expect(find.textContaining('优先尝试私钥'), findsOneWidget);
      expect(_field('private-key-passphrase'), findsNothing);
      expect(_field('host-key'), findsOneWidget);
      await _openField(tester, 'private-key');
      await _type(tester, 'PRIVATE_KEY');
      await _openField(tester, 'private-key-passphrase');
      await _type(tester, 'PRIVATE_PHRASE');
      expect(_row(tester), {
        ..._ssh,
        'private-key': 'PRIVATE_KEY',
        'private-key-passphrase': 'PRIVATE_PHRASE',
      });
      await _openField(tester, 'private-key');
      await _tap(tester, find.text('移除'));
      expect(_field('private-key-passphrase'), findsOneWidget);
      expect(_row(tester)['private-key-passphrase'], 'PRIVATE_PHRASE');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft.values['proxies'], [_ssh]);
      expect(draft.dirty, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HTTP keeps TLS credentials when only suggestions become inactive',
    (tester) async {
      final source = {..._http, 'certificate': 'PRIVATE_CERT'};
      final draft = await _open(tester, source, english: true);
      expect(find.text('Authentication'), findsOneWidget);
      expect(find.textContaining('TLS client certificate'), findsOneWidget);
      expect(_ready(tester, english: true), isFalse);
      await _openField(tester, 'private-key');
      await _type(tester, 'PRIVATE_KEY', english: true);
      expect(_ready(tester, english: true), isTrue);
      await _toggle(tester, 'tls', english: true);
      expect(_row(tester)['tls'], isFalse);
      await _top(tester);
      expect(find.textContaining('plaintext'), findsOneWidget);
      for (final key in ['certificate', 'private-key']) {
        await _showField(tester, key);
        expect(_field(key).hitTestable(), findsOneWidget);
        expect(find.textContaining('PRIVATE_'), findsNothing);
      }
      expect(draft.dirty, isFalse);
      await _tap(tester, _apply(english: true));
      expect(draft.values['proxies'], [
        {...source, 'tls': false, 'private-key': 'PRIVATE_KEY'},
      ]);
      expect(draft.initial['proxies'], [source]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (data, key, english) in [
    (_socks, 'username', false),
    (_relay, 'password', true),
  ]) {
    testWidgets('UTF-8 credential length for ${data["type"]} / $key', (
      tester,
    ) async {
      final draft = await _open(tester, data, english: english);
      final limit = '安' * 85;
      await _openField(tester, key);
      await _type(tester, '${limit}a', english: english);
      expect(_ready(tester, english: english), isFalse);
      expect(
        find.textContaining(english ? '255 UTF-8 bytes' : '255 个 UTF-8 字节'),
        findsOneWidget,
      );
      expect(find.textContaining(limit), findsNothing);
      await _openField(tester, key);
      await _type(tester, limit, english: english);
      expect(_ready(tester, english: english), isTrue);
      expect(draft.dirty, isFalse);
      await _tap(tester, _apply(english: english));
      expect(draft.values['proxies'], [
        {...data, key: limit},
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'TrustTunnel switches to QUIC and keeps additional ALPN entries',
    (tester) async {
      final source = {
        ..._trust,
        'quic': false,
        'alpn': ['h2', 'custom'],
      };
      final draft = await _open(tester, source);
      expect(_ready(tester), isTrue);
      await _toggle(tester, 'quic');
      expect(_ready(tester), isFalse);
      expect(find.textContaining('须包含 h3'), findsOneWidget);
      await _openField(tester, 'alpn');
      await _tap(tester, find.text('添加条目'));
      await _type(tester, 'h3', secret: false);
      await _tap(tester, find.text('完成'));
      expect(_ready(tester), isTrue);
      await _tap(tester, _apply());
      expect(draft.values['proxies'], [
        {
          ...source,
          'quic': true,
          'alpn': ['h2', 'custom', 'h3'],
        },
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TUIC ambiguous keys point to YAML without a false empty token error',
    (tester) async {
      final draft = await _open(tester, _ambiguous, english: true);
      expect(
        find.textContaining('Duplicate authentication fields'),
        findsOneWidget,
      );
      expect(find.textContaining('empty values'), findsNothing);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      expect(_ready(tester, english: true), isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft.dirty, isFalse);
      expect(draft.values['proxies'], [_ambiguous]);
    },
  );
}
