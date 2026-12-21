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

RuntimeFieldSpec _field(
  Map<String, dynamic> row,
  String key, {
  String section = 'proxies',
}) {
  if (section == 'tuic-server') {
    return RuntimeFieldSpec({section: row}, [section, key]);
  }
  if (section == 'inline') {
    return RuntimeFieldSpec(
      {
        'proxy-providers': {
          'lab/a.b': {
            'type': 'inline',
            'payload': [row],
          },
        },
      },
      ['proxy-providers', 'lab/a.b', 'payload', '0', key],
    );
  }
  return RuntimeFieldSpec(
    {
      section: [row],
    },
    [section, '0', key],
  );
}

void main() {
  for (final (type, key, title, language) in [
    ('hysteria2', 'obfs', '混淆方式', 'zh'),
    ('mieru', 'handshake-mode', 'Handshake mode', 'en'),
    ('tuic', 'udp-relay-mode', 'UDP 转发模式', 'zh'),
  ]) {
    testWidgets('search and field controls mask unknown $type choices', (
      tester,
    ) async {
      final input = <String, dynamic>{
        'proxies': [
          {
            'name': 'example',
            'type': type,
            key: 'PRIVATE_OPTION',
            'obfs-password': 'PRIVATE_CREDENTIAL',
          },
        ],
      };
      final draft = RuntimeDraft(
        RuntimeDocument(
          RuntimeInput((source: input, normalized: input), {}, '1/sample'),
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
        dark: language == 'zh',
        locale: Locale(language, language == 'zh' ? 'CN' : 'US'),
        page: RuntimeView(
          initialQuery: 'proxies.0.$key',
          preview: RuntimeInspection(draft),
        ),
      );
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await tester.tap(find.text(title).first);
      await tester.pumpAndSettle();
      if (type == 'hysteria2') {
        expect(find.byType(RuntimeProtocolEditor), findsOneWidget);
        final field = find.byKey(const ValueKey('protocol-field-obfs'));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
      }
      final select = find.byType(DropdownButton<String>);
      await tester.ensureVisible(select);
      await tester.pumpAndSettle();
      await tester.tap(select);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('PRIVATE_', skipOffstage: false),
        findsNothing,
      );
      expect(
        find.text(language == 'zh' ? '保留原值' : 'Keep original'),
        findsWidgets,
      );
      if (type == 'hysteria2') {
        await tester.tap(find.text('无').last);
        await tester.pumpAndSettle();
        expect(find.text('无'), findsWidgets);
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        final editor = tester.widget<RuntimeProtocolEditor>(
          find.byType(RuntimeProtocolEditor),
        );
        expect(editor.model.row[key], '');
        expect(editor.model.row.containsKey('obfs-password'), isFalse);
        expect(find.text('无'), findsWidgets);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(draft.dirty, isFalse);
        expect(draft.values['proxies'][0][key], 'PRIVATE_OPTION');
        expect(
          draft.values['proxies'][0]['obfs-password'],
          'PRIVATE_CREDENTIAL',
        );
      } else {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(language == 'zh' ? '写入草稿' : 'Apply to draft'),
        );
        await tester.pumpAndSettle();
        expect(draft.dirty, isFalse);
      }
      expect(find.textContaining('PRIVATE_'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final section in ['listeners', 'proxies', 'inline']) {
    test('Hysteria2 obfs and Gecko lengths are scoped to $section', () {
      final data = <String, dynamic>{
        'type': 'hysteria2',
        'obfs': '',
        'obfs-password': 'PRIVATE_VALUE',
      };
      RuntimeFieldSpec field(String name) =>
          _field(data, name, section: section);
      final mode = field('obfs');
      expect(mode.datagramObfs, isTrue);
      expect(mode.protocolSelector, isTrue);
      expect(mode.choices, ['', 'salamander', 'gecko']);
      expect(RuntimeFieldControl(mode, '', _en).parse(), '');
      expect(mode.decoderNote(_zh), contains('默认不混淆'));
      expect(field('obfs-password').choices, isNull);
      data['obfs'] = 'gecko';
      expect(mode.decoderNote(_en), contains('password'));
      expect(field('obfs-min-packet-size').decoderNote(_en), contains('512'));
      expect(field('obfs-max-packet-size').decoderNote(_en), contains('2048'));
      data['obfs'] = 'salamander';
      expect(
        field('obfs-max-packet-size').decoderNote(_zh),
        contains('仅 Gecko'),
      );
      data['obfs'] = 'PRIVATE_VALUE';
      expect(mode.decoderNote(_zh), isNot(contains('PRIVATE_VALUE')));
      expect(
        RuntimeFieldControl(mode, data['obfs'], _en).parse(),
        'PRIVATE_VALUE',
      );
      data['type'] = 'ssr';
      expect(mode.datagramObfs, isFalse);
      expect(mode.protocolSelector, isFalse);
      expect(mode.choices, isNull);
      expect(mode.decoderNote(_en), isNull);
    });
  }

  test('Hysteria2 hopping preserves quoted ranges and numeric seconds', () {
    final data = <String, dynamic>{'type': 'hysteria2'};
    final hop = _field(data, 'hop-interval', section: 'inline');
    expect(hop.unit, 's');
    expect(hop.decoderNote(_en), contains('ports'));
    data['ports'] = '8000-8100';
    expect(hop.decoderNote(_en), contains('10-30'));
    expect(hop.decoderNote(_zh), contains('5 秒'));
    for (final value in ['10-30', 12, '30']) {
      expect(RuntimeFieldControl(hop, value, _en).parse(), value);
    }
  });

  test(
    'Mieru enums are exact wire spellings, idle timeout is inbound only',
    () {
      final row = <String, dynamic>{'type': 'mieru'};
      final handshake = _field(row, 'handshake-mode', section: 'inline');
      expect(handshake.choices, [
        'HANDSHAKE_DEFAULT',
        'HANDSHAKE_STANDARD',
        'HANDSHAKE_NO_WAIT',
      ]);
      expect(handshake.decoderNote(_en), contains('response'));
      final multiplex = _field(row, 'multiplexing');
      expect(multiplex.choices, [
        'MULTIPLEXING_DEFAULT',
        'MULTIPLEXING_OFF',
        'MULTIPLEXING_LOW',
        'MULTIPLEXING_MIDDLE',
        'MULTIPLEXING_HIGH',
      ]);
      expect(multiplex.decoderNote(_zh), contains('低复用'));
      row['multiplexing'] = 'MULTIPLEXING_HIGH';
      expect(multiplex.decoderNote(_en), isNull);
      expect(
        _field(row, 'handshake-mode', section: 'listeners').choices,
        isNull,
      );
      final idle = _field(row, 'tcp-idle-timeout', section: 'listeners');
      expect(idle.unit, 's');
      expect(idle.decoderNote(_zh), contains('60 秒'));
      expect(RuntimeFieldControl(idle, '60', _en).parse(), '60');
      expect(_field(row, 'tcp-idle-timeout').decoderNote(_en), isNull);
    },
  );

  test('TUIC routes distinguish v4 timeouts, weak flags and SNI risk', () {
    final row = <String, dynamic>{
      'type': 'tuic',
      'disable-sni': 1,
      'skip-cert-verify': false,
      'request-timeout': '0',
      'heartbeat-interval': -1,
      'token': 'PRIVATE_VALUE',
    };
    final snapshot = jsonEncode(row);
    RuntimeFieldSpec field(String name) => _field(row, name, section: 'inline');
    expect(field('disable-sni').decoderNote(_zh), contains('跳过默认 TLS 证书验证'));
    expect(field('sni').decoderNote(_en), contains('clears'));
    expect(
      field('skip-cert-verify').decoderNote(_en),
      contains('cannot restore'),
    );
    expect(field('request-timeout').unit, 'ms');
    expect(field('request-timeout').decoderNote(_en), contains('8000 ms'));
    expect(field('heartbeat-interval').decoderNote(_en), contains('10000 ms'));
    expect(jsonEncode(row), snapshot);
    row['token'] = '';
    row['disable-sni'] = 0;
    expect(
      field('request-timeout').decoderNote(_en),
      contains('Only used by TUIC v4'),
    );
    expect(field('sni').decoderNote(_en), isNull);
    expect(field('skip-cert-verify').decoderNote(_zh), isNull);
    row.remove('disable-sni');
    row['disable_sni'] = true;
    expect(field('skip-cert-verify').decoderNote(_zh), contains('已禁用 SNI'));
    expect(
      field('disable_sni').decoderNote(_en),
      contains('verification is skipped'),
    );
    row['DISABLE-SNI'] = 0;
    expect(field('disable-sni').decoderNote(_en), contains('Multiple aliases'));
    row['disable-sni'] = 0;
    expect(field('disable_sni').decoderNote(_en), contains('takes precedence'));
    expect(field('skip-cert-verify').decoderNote(_en), isNull);
    row['type'] = 'ss';
    expect(field('disable-sni').decoderNote(_en), isNull);
  });

  test(
    'TUIC controller defaults differ by decoder and retain unknown values',
    () {
      final row = <String, dynamic>{'type': 'tuic'};
      final mode = _field(row, 'udp-relay-mode');
      expect(mode.choices, ['native', 'quic']);
      expect(mode.decoderNote(_en), contains('native'));
      row['udp-relay-mode'] = 'PRIVATE_VALUE';
      expect(mode.decoderNote(_en), isNot(contains('PRIVATE_VALUE')));
      expect(
        _field(row, 'udp-relay-mode', section: 'listeners').choices,
        isNull,
      );
      for (final section in ['proxies', 'inline', 'tuic-server', 'listeners']) {
        final field = _field(row, 'congestion-controller', section: section);
        expect(field.choices, [
          'cubic',
          'new_reno',
          'bbr_meta_v1',
          'bbr_meta_v2',
          'bbr',
        ]);
        expect(
          field.decoderNote(_en),
          contains(section == 'listeners' ? 'bbr' : 'QUIC'),
        );
        row['congestion-controller'] = 'PRIVATE_VALUE';
        expect(field.decoderNote(_en), isNot(contains('PRIVATE_VALUE')));
        expect(
          RuntimeFieldControl(field, row['congestion-controller'], _en).parse(),
          'PRIVATE_VALUE',
        );
        row.remove('congestion-controller');
      }
      for (final section in ['listeners', 'tuic-server']) {
        for (final (key, ms) in [
          ('max-idle-time', 15000),
          ('authentication-timeout', 1000),
        ]) {
          final field = _field(row, key, section: section);
          expect(field.unit, 'ms');
          expect(field.decoderNote(_en), contains('$ms ms'));
        }
      }
      row['type'] = 'shadowquic';
      expect(_field(row, 'congestion-controller').datagramChoice, isFalse);
    },
  );
}
