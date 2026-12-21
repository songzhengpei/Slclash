import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

RuntimeFieldSpec _field(Document row, String key) =>
    RuntimeFieldSpec(_input(row), [..._inline, key]);

Future<RuntimeDraft> _search(
  WidgetTester tester,
  Document row,
  String query, {
  bool english = false,
}) async {
  final input = _input(row);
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
  await mountTools(
    tester,
    width: 320,
    scale: 1.3,
    dark: !english,
    locale: english ? const Locale('en', 'US') : const Locale('zh', 'CN'),
    page: RuntimeView(initialQuery: query, preview: RuntimeInspection(draft)),
  );
  return draft;
}

Finder _label(String title) =>
    find.byWidgetPredicate((w) => w is Text && w.data == title);
Finder get _visibleSecret => find.byWidgetPredicate(
  (w) => w is Text && (w.data ?? '').contains('PRIVATE_'),
);

void main() {
  testWidgets('opening TLS in search explains what turning it off exposes', (
    tester,
  ) async {
    final draft = await _search(tester, {
      'type': 'http',
      'name': 'local',
      'tls': true,
      'username': 'PRIVATE_LOGIN',
      'password': 'PRIVATE_PASS',
    }, '启用 TLS');
    await tester.tap(_label('启用 TLS'));
    await tester.pumpAndSettle();
    expect(find.textContaining('关闭 TLS 后'), findsWidgets);
    expect(_visibleSecret, findsNothing);
    expect(draft.dirty, isFalse);
    for (final type in ['http', 'socks5', 'gost-relay']) {
      for (final key in ['username', 'password']) {
        expect(
          _field({'type': type}, key).accountNotice(_en),
          contains('plaintext'),
        );
        expect(
          _field({'type': type, 'tls': true}, key).accountNotice(_en),
          isNull,
        );
      }
    }
  });
  test(
    'HTTP CONNECT headers are private and Basic has exact-key precedence',
    () {
      final row = <String, dynamic>{
        'type': 'http',
        'headers': {'Proxy-Authorization': 'PRIVATE_AUTH'},
      };
      final spec = _field(row, 'headers');
      expect(spec.decoderNote(_en), contains('clear text'));
      row['username'] = 'PRIVATE_USER';
      row['password'] = 'PRIVATE_PASSWORD';
      expect(spec.decoderNote(_en), contains('replaces'));
      expect(spec.decoderNote(_zh), isNot(contains('PRIVATE_')));
      expect(
        RuntimeFieldSpec(_input(row), [
          ..._inline,
          'headers',
          'private-key',
        ]).accountType,
        isNull,
      );
      expect(
        RuntimeFieldSpec(
          {
            'listeners': [row],
          },
          ['listeners', '0', 'headers'],
        ).accountType,
        isNull,
      );
    },
  );

  test(
    'HTTP, SOCKS5 and GOST use conditional TLS without mutating credentials',
    () {
      for (final type in ['http', 'socks5', 'gost-relay']) {
        final row = <String, dynamic>{
          'type': type,
          'private-key': 'PRIVATE_KEY',
          'skip-cert-verify': 1,
        };
        final before = jsonEncode(row);
        final key = _field(row, 'private-key');
        expect(key.decoderNote(_en), contains('TLS is off'));
        expect(jsonEncode(row), before);
        row['TLS'] = 1;
        expect(key.decoderNote(_zh), contains('客户端证书'));
        final skip = _field(row, 'skip-cert-verify');
        expect(skip.accountNotice(_en), contains('impostor'));
        expect(skip.decoderNote(_en), isNull);
        row['name_cert_verify'] = 'example.invalid';
        expect(skip.decoderNote(_en), contains('Custom certificate checks'));
        expect(_field(row, 'username').decoderNote(_en), isNull);
        expect(_field(row, 'password').decoderNote(_en), isNull);
        expect(_field(row, 'tls').decoderNote(_en), isNull);
        if (type == 'socks5') {
          expect(
            _field(row, 'udp').decoderNote(_en),
            contains('TCP connections only'),
          );
        }
        if (type == 'gost-relay') {
          expect(_field(row, 'forward').decoderNote(_zh), contains('中继服务器'));
        }
      }
    },
  );

  test('SSH separates login authentication and server identity', () {
    final row = <String, dynamic>{
      'type': 'ssh',
      'host-key': [],
      'host-key-algorithms': [],
    };
    final host = _field(row, 'host-key');
    expect(host.accountNotice(_zh), contains('不验证服务器身份'));
    expect(host.decoderNote(_zh), contains('OpenSSH'));
    expect(
      _field(row, 'host-key-algorithms').decoderNote(_en),
      contains('no algorithm'),
    );
    expect(
      _field(row, 'private-key-passphrase').decoderNote(_en),
      contains('Unused'),
    );
    row['private_key'] = 'PRIVATE_KEY';
    expect(
      _field(row, 'private-key-passphrase').decoderNote(_en),
      contains('unlock'),
    );
    row['host-key'] = ['PRIVATE_SERVER_KEY'];
    expect(host.decoderNote(_en), contains('OpenSSH server public key'));
    expect(host.decoderNote(_zh), isNot(contains('PRIVATE_SERVER_KEY')));
  });

  test('TrustTunnel always uses TLS, with distinct HTTP/2 and QUIC paths', () {
    final row = <String, dynamic>{
      'type': 'trusttunnel',
      'quic': 0,
      'alpn': ['h2', 'extra'],
      'congestion-controller': 'custom',
      'ech-opts': {'enable': 1, 'config': 'PRIVATE_ECH'},
    };
    RuntimeFieldSpec field(String key) => _field(row, key);
    expect(field('alpn').decoderNote(_en), contains('h2'));
    expect(field('fingerprint').decoderNote(_en), contains('SHA-256'));
    expect(field('cwnd').decoderNote(_en), contains('QUIC is off'));
    expect(
      field('max-connections').decoderNote(_en),
      contains('8 connections'),
    );
    final query = RuntimeFieldSpec(_input(row), [
      ..._inline,
      'ech-opts',
      'query-server-name',
    ]);
    expect(query.decoderNote(_en), contains('bypasses DNS'));
    row['quic'] = 1;
    expect(field('alpn').decoderNote(_zh), contains('h3'));
    expect(field('client-fingerprint').decoderNote(_zh), contains('原值保留'));
    final cc = field('congestion-controller');
    expect(cc.choices, contains('new_reno'));
    expect(RuntimeFieldControl(cc, 'custom', _en).parse(), 'custom');
    row['congestion-controller'] = 'bbr';
    expect(field('bbr-profile').choices, [
      'conservative',
      'standard',
      'aggressive',
    ]);
    expect(field('cwnd').decoderNote(_en), contains('32'));
    row['max-streams'] = 3;
    expect(field('min-streams').decoderNote(_en), contains('maximum stream'));
    expect(row['alpn'], ['h2', 'extra']);
  });

  for (final english in [false, true]) {
    testWidgets(
      'inline SSH search distinguishes public and private keys · en=$english',
      (tester) async {
        final title = english ? 'Login private key' : '登录私钥';
        final draft = await _search(
          tester,
          {
            'type': 'ssh',
            'name': 'local',
            'username': 'PRIVATE_USER',
            'private-key': 'PRIVATE_KEY',
            'host-key': ['PRIVATE_SERVER_KEY'],
            'private-key-passphrase': 'PRIVATE_PHRASE',
          },
          title,
          english: english,
        );
        expect(_visibleSecret, findsNothing);
        expect(_label(title), findsOneWidget);
        await tester.tap(_label(title));
        await tester.pumpAndSettle();
        final input = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        expect(tester.widget<TextField>(input).obscureText, isTrue);
        expect(_visibleSecret, findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final public = english ? 'Server host keys' : '服务器公钥';
        await tester.enterText(find.byType(TextField).first, public);
        await tester.pumpAndSettle();
        expect(_label(public), findsWidgets);
        expect(_visibleSecret, findsNothing);
        expect(draft.dirty, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('HTTP header names and credentials stay hidden in details', (
    tester,
  ) async {
    final draft = await _search(tester, {
      'type': 'http',
      'name': 'local',
      'username': 'PRIVATE_LOGIN',
      'password': 'PRIVATE_PASS',
      'headers': {'PRIVATE_HEADER': 'PRIVATE_VALUE'},
    }, '代理请求头');
    await tester.tap(_label('代理请求头'));
    await tester.pumpAndSettle();
    expect(_visibleSecret, findsNothing);
    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();
    expect(_visibleSecret, findsNothing);
    final input = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(input).obscureText, isTrue);
    expect(draft.dirty, isFalse);
    expect(tester.takeException(), isNull);
  });
}
