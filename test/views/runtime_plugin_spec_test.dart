import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:flutter_test/flutter_test.dart';

RuntimeProtocolDraft _proxy(
  String type,
  Map<String, dynamic> settings,
) => RuntimeProtocolDraft(
  {
    'proxies': [
      {
        'name': 'fixture',
        'type': type,
        'server': '192.0.2.1',
        'port': 443,
        if (type == 'ss') ...{'cipher': 'aes-128-gcm', 'password': 'fixture'},
        if (type == 'snell') 'psk': 'fixture',
        ...settings,
      },
    ],
  },
  ['proxies', '0'],
);

void main() {
  test(
    'changing transport picks its own prefilled options, restores a local edit and preserves extensions',
    () {
      final model = _proxy('vmess', {
        'network': 'ws',
        'ws-opts': {
          'headers': {'Cookie': 'private'},
        },
        'grpc-opts': {'grpc-service-name': 'original'},
        'mkcp-opts': {'tti': 35},
        'extension': true,
      });
      model.select('network', 'grpc');
      expect(model.row['grpc-opts'], {'grpc-service-name': 'original'});
      expect(model.excluded, isNot(contains('grpc-opts')));
      expect(model.row.containsKey('ws-opts'), isFalse);
      model.row['grpc-opts']['grpc-service-name'] = 'changed';
      model.select('network', 'kcp');
      expect(model.row['mkcp-opts'], {'tti': 35});
      model.row['mkcp-opts']['tti'] = 50;
      model.select('network', 'mkcp');
      expect(model.row['mkcp-opts'], {'tti': 50});
      model.select('network', 'ws');
      expect(model.row, model.original);
      model.select('network', 'grpc');
      expect(model.row['grpc-opts']['grpc-service-name'], 'changed');
      expect(model.original['grpc-opts']['grpc-service-name'], 'original');
      expect(model.row['extension'], isTrue);
      model.select('network', 'kcp');
      expect(model.row['mkcp-opts'], {'tti': 50});
    },
  );

  test(
    'Snell v1 defaults, v5 compatibility, v6 byte count and mode constraints',
    () {
      ProtocolIssue? issue(Map<String, dynamic> options) =>
          _proxy('snell', options).validate();
      expect(issue({'udp': true})?.problem, ProtocolProblem.conflict);
      expect(
        issue({'version': '0', 'udp': 1})?.problem,
        ProtocolProblem.conflict,
      );
      expect(issue({'version': 5, 'udp': 1}), isNull);
      expect(
        issue({'version': 5, 'mode': 'default'})?.problem,
        ProtocolProblem.conflict,
      );
      final v6 = {'version': 6, 'mode': 'default', 'psk': '中文测试'};
      expect(issue(v6), isNull);
      expect(issue({...v6, 'psk': 'a' * 255}), isNull);
      for (final invalid in ['a' * 11, 'a' * 256, '中文测']) {
        expect(
          issue({...v6, 'psk': invalid})?.problem,
          ProtocolProblem.invalid,
        );
      }
      for (final mode in ['http', 'tls']) {
        expect(
          issue({
            ...v6,
            'obfs-opts': {'mode': mode},
          })?.problem,
          ProtocolProblem.conflict,
        );
      }
      expect(_proxy('snell', {}).available('mode'), isFalse);
      expect(_proxy('snell', v6).available('mode'), isTrue);
    },
  );

  test(
    'inline Snell modes use the correct owner even with a dotted provider name',
    () {
      final root = <String, dynamic>{
        'proxy-providers': {
          'a/b.c': {
            'type': 'inline',
            'payload': [
              {
                'type': 'snell',
                'name': 'A',
                'version': 6,
                'obfs-opts': {'mode': 'jls'},
              },
            ],
          },
        },
      };
      final spec = RuntimeFieldSpec(root, [
        'proxy-providers',
        'a/b.c',
        'payload',
        '0',
        'obfs-opts',
        'mode',
      ]);
      expect(spec.snellSelector, isTrue);
      expect(spec.choices, ['shadow-tls', 'restls', 'jls']);
    },
  );
  for (final entry in <String, Map<String, dynamic>>{
    'obfs': {'mode': 'tls'},
    'v2ray-plugin': {'mode': 'websocket'},
    'gost-plugin': {'mode': 'websocket'},
    'jls': {'host': 'localhost', 'username': 'fixture', 'password': 'private'},
    'restls': {
      'host': 'localhost',
      'password': 'private',
      'version-hint': 'tls13',
    },
    'shadow-tls': {'host': 'localhost'},
    'kcptun': {},
  }.entries) {
    test(
      'SS ${entry.key} validates its own options without migrating another plugin',
      () {
        final model = _proxy('ss', {
          'plugin': entry.key,
          'plugin-opts': entry.value,
        });
        expect(model.validate(), isNull);
        for (final key in entry.value.keys) {
          model.row['plugin-opts'] = Map.of(entry.value)..remove(key);
          expect(model.validate()?.field, 'plugin-opts.$key');
        }
        model.row['plugin-opts'] = Map.of(entry.value);
        model.select('plugin', entry.key == 'kcptun' ? 'obfs' : 'kcptun');
        expect(model.row.containsKey('plugin-opts'), isFalse);
        model.select('plugin', entry.key);
        expect(model.row, model.original);
      },
    );
  }
  test(
    'only enabled plugin TLS has editable suggestions for client certificates',
    () {
      for (final name in ['gost-plugin', 'v2ray-plugin']) {
        expect(pluginAvailable('private-key', {}, name, snell: false), isFalse);
        expect(
          pluginAvailable('private-key', {'tls': 1}, name, snell: false),
          isTrue,
        );
        expect(
          _proxy('ss', {
            'plugin': name,
            'plugin-opts': {'mode': 'tls'},
          }).validate()?.field,
          'plugin-opts.mode',
        );
      }
      expect(pluginAvailable('password', {}, 'vendor', snell: false), isFalse);
      expect(pluginAvailable('username', {}, 'jls', snell: true), isTrue);
      expect(pluginAvailable('username', {}, 'http', snell: true), isFalse);
    },
  );

  test(
    'legacy selectors and option aliases cannot slip through a mode switch',
    () {
      for (final alias in ['Plugin_Opts', 'plugin_opts', 'Plugin-Opts']) {
        final m = _proxy('ss', {
          'plugin': 'jls',
          alias: {'password': 'fixture'},
        });
        expect(selectorNeedsYaml(m.root, [...m.path, 'plugin']), isTrue);
        m.select('plugin', 'kcptun');
        expect(m.row, m.original);
        m.row['plugin-opts'] = {'mode': 'http'};
        expect(selectorNeedsYaml(m.root, [...m.path, 'plugin']), isTrue);
      }
      final network = _proxy('vless', {
        'network': 'ws',
        'WS_OPTS': {'path': '/test'},
      });
      network.select('network', 'grpc');
      expect(network.row, network.original);
      final snell = _proxy('snell', {
        'obfs-opts': {'Mode': 'jls', 'password': 'fixture'},
      });
      snell.selectSnellMode('tls');
      expect(snell.row, snell.original);
      final inline = <String, dynamic>{
        'proxy-providers': {
          'p': {
            'payload': [
              {
                'type': 'snell',
                'obfs_opts': {'mode': 'jls'},
              },
            ],
          },
        },
      };
      for (final k in ['obfs-opts', 'obfs_opts']) {
        expect(
          selectorNeedsYaml(inline, [
            'proxy-providers',
            'p',
            'payload',
            '0',
            k,
            'mode',
          ]),
          isTrue,
        );
      }
    },
  );
  test(
    'search suggestions follow the same branch without erasing unknown values',
    () {
      final m = _proxy('ss', {
        'plugin': 'v2ray-plugin',
        'plugin-opts': {'vendor': 1},
      });
      final path = [...m.path, 'plugin-opts'];
      expect(
        runtimeSuggestedFields(m.root, path),
        isNot(contains('certificate')),
      );
      m.row['plugin-opts']['tls'] = true;
      expect(runtimeSuggestedFields(m.root, path), contains('certificate'));
      expect(m.row['plugin-opts']['vendor'], 1);
      final snell = _proxy('snell', {'version': '0x6', 'psk': 'test-fixture'});
      expect(snell.available('mode'), isTrue);
      expect(snell.validate(), isNull);
      expect(runtimeSuggestedFields(snell.root, [...snell.path, 'obfs-opts']), [
        'mode',
      ]);
      final ws = _proxy('vmess', {'network': 'ws'});
      expect(runtimeSuggestedFields(ws.root, ws.path), contains('ws-opts'));
      expect(
        runtimeSuggestedFields(ws.root, ws.path),
        isNot(contains('grpc-opts')),
      );
    },
  );
}
