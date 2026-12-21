import 'dart:convert';

import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:flutter_test/flutter_test.dart';

const _jls = {'username': 'fixture', 'password': 'private-marker'};
const _reality = {'public-key': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'};
const _prefix = 'xhttp-opts.download-settings';

RuntimeProtocolDraft _proxy(
  String type,
  Document values, {
  bool inline = false,
}) {
  final row = {
    'name': 'synthetic',
    'type': type,
    'server': '192.0.2.42',
    'port': 443,
    if (type == 'vmess') ...{'alterId': 0, 'cipher': 'auto'},
    if (type == 'vmess' || type == 'vless')
      'uuid': '00000000-0000-4000-8000-000000000001'
    else
      'password': 'fixture',
    ...values,
  };
  if (inline) {
    return RuntimeProtocolDraft(
      {
        'proxy-providers': {
          'p': {
            'type': 'inline',
            'payload': [row],
          },
        },
      },
      ['proxy-providers', 'p', 'payload', '0'],
    );
  }
  return RuntimeProtocolDraft(
    {
      'proxies': [row],
    },
    ['proxies', '0'],
  );
}

ProtocolIssue? _xhttp({
  Document upstream = const {},
  Document? download,
  String mode = 'auto',
  bool inline = false,
}) => _proxy('vless', {
  'network': 'xhttp',
  ...upstream,
  'xhttp-opts': {'mode': mode, 'download-settings': ?download},
}, inline: inline).validate();

void main() {
  test(
    'unknown options, empty blocks and disabled parse inputs never select a security mode',
    () {
      for (final type in ['vmess', 'vless', 'trojan', 'anytls']) {
        final model = _proxy(type, {
          'ech-opts': {'enable': false, 'config': 'unused'},
          'shadow-tls-opts': {'version': '0', 'password': '', 'future': true},
          'restls-opts': {'version-hint': '', 'restls-script': ''},
          'jls-opts': {'username': '', 'password': ''},
          'reality-opts': {
            'short-id': 'ignored',
            'support-x25519mlkem768': true,
          },
          'tlsmirror-opts': {'future': 'private-marker'},
          'xhttp-opts': {
            'mode': 'ignored',
            'download-settings': {'tls': false},
          },
        });
        final snapshot = jsonEncode(model.root);
        expect(model.validate(), isNull, reason: type);
        expect(jsonEncode(model.root), snapshot);
      }
    },
  );

  test(
    'only supported options activate and TLS is implicit in Trojan and AnyTLS',
    () {
      for (final type in ['vmess', 'vless']) {
        expect(
          _proxy(type, {'jls-opts': _jls}).validate()?.problem,
          ProtocolProblem.tls,
        );
        expect(_proxy(type, {'tls': 1, 'jls-opts': _jls}).validate(), isNull);
      }
      for (final type in ['trojan', 'anytls']) {
        expect(
          _proxy(type, {
            'jls-opts': _jls,
            'tlsmirror-opts': {'primary-key': 'ignored'},
          }).validate(),
          isNull,
        );
      }
      for (final type in ['trojan', 'anytls', 'vmess', 'vless']) {
        final issue = _proxy(type, {
          'tls': true,
          'jls-opts': _jls,
          'reality-opts': _reality,
        }).validate();
        expect(
          issue?.problem,
          type == 'anytls' ? null : ProtocolProblem.conflict,
        );
        expect(issue.toString(), isNot(contains('private-marker')));
      }
      expect(
        _proxy('vmess', {
          'tlsmirror-opts': {'primary-key': 'private-marker'},
        }).validate()?.problem,
        ProtocolProblem.tls,
      );
      expect(
        _proxy('vless', {
          'tlsmirror-opts': {'primary-key': 'ignored'},
        }).validate(),
        isNull,
      );
    },
  );

  test(
    'ShadowTLS and Restls defaults, partial JLS and REALITY formats follow Parse',
    () {
      ProtocolIssue? parse(String key, Document options) =>
          _proxy('trojan', {key: options}).validate();
      expect(parse('shadow-tls-opts', {'version': '1'}), isNull);
      expect(
        parse('shadow-tls-opts', {'version': 0, 'password': 'fixture'}),
        isNull,
      );
      expect(
        parse('shadow-tls-opts', {'version': 4})?.field,
        'shadow-tls-opts.version',
      );
      expect(parse('restls-opts', {'version-hint': 'TLS12'}), isNull);
      expect(
        parse('restls-opts', {'restls-script': 'private-marker'})?.field,
        'restls-opts.version-hint',
      );
      expect(
        parse('restls-opts', {'version-hint': 'tls11'})?.problem,
        ProtocolProblem.invalid,
      );
      expect(
        parse('jls-opts', {'username': 'fixture'})?.field,
        'jls-opts.password',
      );
      expect(
        parse('jls-opts', {'password': 'private-marker'})?.field,
        'jls-opts.username',
      );
      expect(parse('reality-opts', {..._reality, 'short-id': '00A1'}), isNull);
      expect(
        parse('reality-opts', {..._reality, 'short-id': 'abc'})?.field,
        'reality-opts.short-id',
      );
      expect(
        parse('reality-opts', {'public-key': 'private-marker'})?.field,
        'reality-opts.public-key',
      );
    },
  );

  test('only VMess kcp and mkcp reject the three TCP-only modes', () {
    for (final network in ['kcp', 'mkcp', 'mekya', 'ws']) {
      for (final option in [
        {
          'shadow-tls-opts': {'version': 3},
        },
        {
          'restls-opts': {'version-hint': 'tls13'},
        },
        {'jls-opts': _jls},
        {'reality-opts': _reality},
        {
          'tlsmirror-opts': {'primary-key': 'fixture'},
        },
      ]) {
        final blocked =
            {'kcp', 'mkcp'}.contains(network) &&
            !{'reality-opts', 'tlsmirror-opts'}.contains(option.keys.single);
        final issue = _proxy('vmess', {
          'network': network,
          'tls': true,
          ...option,
        }).validate();
        expect(issue?.problem, blocked ? ProtocolProblem.conflict : null);
      }
    }
  });

  for (final inline in [false, true]) {
    test(
      'XHTTP mode choices, defaults and download pointer, inline=$inline',
      () {
        for (final mode in ['', 'auto', 'stream-up', 'packet-up']) {
          expect(
            _xhttp(
              mode: mode,
              upstream: {'tls': true, 'reality-opts': _reality},
              download: {},
              inline: inline,
            ),
            isNull,
          );
        }
        expect(_xhttp(mode: 'stream-one', inline: inline), isNull);
        expect(
          _xhttp(mode: 'stream-one', download: {}, inline: inline)?.problem,
          ProtocolProblem.conflict,
        );
        expect(
          _xhttp(mode: 'private-marker', inline: inline)?.field,
          'xhttp-opts.mode',
        );
        expect(
          _xhttp(download: {'port': 0}, inline: inline)?.field,
          '$_prefix.port',
        );
        expect(
          _xhttp(download: {'port': 65536}, inline: inline)?.field,
          '$_prefix.port',
        );
        expect(_xhttp(download: {'port': '443'}, inline: inline), isNull);
      },
    );
  }

  test(
    'each download security pointer replaces, rather than merges with, its upload block',
    () {
      const upstream = {'tls': true, 'jls-opts': _jls};
      expect(
        _xhttp(upstream: upstream, download: {'tls': false})?.problem,
        ProtocolProblem.tls,
      );
      expect(
        _xhttp(upstream: upstream, download: {'tls': false, 'jls-opts': {}}),
        isNull,
      );
      expect(
        _xhttp(
          upstream: upstream,
          download: {
            'jls-opts': {'username': 'fixture'},
          },
        )?.field,
        '$_prefix.jls-opts.password',
      );
      final conflict = _xhttp(
        upstream: upstream,
        download: {
          'shadow-tls-opts': {'version': 3},
        },
      );
      expect(conflict?.problem, ProtocolProblem.conflict);
      expect(conflict?.field, contains('$_prefix.jls-opts'));
      expect(
        _xhttp(
          upstream: upstream,
          download: {
            'jls-opts': {},
            'shadow-tls-opts': {'version': 3},
          },
        ),
        isNull,
      );
      expect(_xhttp(download: {'tls': true, 'jls-opts': _jls}), isNull);
      expect(
        _xhttp(download: {'jls-opts': _jls})?.problem,
        ProtocolProblem.tls,
      );
    },
  );

  test(
    'HTTP/3 is selected by exactly [h3], with independent upload and download checks',
    () {
      const h3 = {
        'alpn': ['h3'],
      };
      expect(_xhttp(upstream: h3)?.problem, ProtocolProblem.tls);
      expect(
        _xhttp(
          upstream: {
            'alpn': ['h3', 'h2'],
          },
        ),
        isNull,
      );
      expect(
        _xhttp(upstream: {...h3, 'tls': true, 'jls-opts': _jls})?.problem,
        ProtocolProblem.conflict,
      );
      expect(
        _xhttp(upstream: {...h3, 'tls': true}, download: {'tls': false})?.field,
        '$_prefix.alpn',
      );
      expect(
        _xhttp(
          upstream: {...h3, 'tls': true},
          download: {'tls': false, 'alpn': []},
        ),
        isNull,
      );
      expect(
        _xhttp(
          upstream: {'tls': true, 'jls-opts': _jls},
          download: h3,
        )?.problem,
        ProtocolProblem.conflict,
      );
    },
  );

  test(
    'ECH is optional and independent, DNS fallback and disabled overrides are allowed',
    () {
      expect(
        _xhttp(
          upstream: {
            'ech-opts': {'enable': true},
          },
        ),
        isNull,
      );
      expect(
        _xhttp(
          upstream: {
            'tls': true,
            'jls-opts': _jls,
            'ech-opts': {'enable': 1, 'config': 'YQ=='},
          },
        ),
        isNull,
      );
      expect(
        _xhttp(
          download: {
            'ech-opts': {'enable': true, 'config': 'private-marker'},
          },
        )?.field,
        '$_prefix.ech-opts.config',
      );
      expect(
        _xhttp(
          download: {
            'ech-opts': {'enable': false, 'config': 'private-marker'},
          },
        ),
        isNull,
      );
    },
  );

  test(
    'only active XHTTP reuse managers consume ranges, preserving blank defaults',
    () {
      ProtocolIssue? check(Document options) => _proxy('vless', {
        'network': 'xhttp',
        'xhttp-opts': options,
      }).validate();
      const down = {
        'download-settings': {
          'reuse-settings': {'max-connections': '8-2'},
        },
      };
      expect(check(down), isNull);
      expect(
        check({...down, 'reuse-settings': {}})?.field,
        '$_prefix.reuse-settings.max-connections',
      );
      expect(
        check({'sc-max-each-post-bytes': '0-0'})?.field,
        'xhttp-opts.sc-max-each-post-bytes',
      );
      expect(
        check({
          'sc-min-posts-interval-ms': '0-2',
          'reuse-settings': {
            'max-connections': '0',
            'max-concurrency': '  ',
            'future': 'preserve',
          },
        }),
        isNull,
      );
      expect(
        _xhttp(
          download: {
            'port': '0x1bb',
            'tls': true,
            'shadow-tls-opts': {'version': '0b11'},
          },
        ),
        isNull,
      );
    },
  );
}
