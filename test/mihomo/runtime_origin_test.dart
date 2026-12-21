import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/runtime_defaults.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_origin.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('core defaults cover the exact pinned top-level schema', () {
    expect(runtimeDefaults.keys, unorderedEquals(runtimeSchema['']!.keys));
    expect(runtimeDefaults['ipv6'], true);
    expect(runtimeDefaults['dns']['ipv6'], false);
  });
  test(
    'present null, false, zero, empty, absent, normalized and app defaults',
    () {
      final source = <String, dynamic>{
        'a': null,
        'b': false,
        'c': 0,
        'd': '',
        'foo': 'ABC',
      };
      final normal = {
        ...source,
        'foo': 'abc',
        'etag-support': true,
        'ipv6': true,
      };
      final inherited = {...normal, 'ipv6': false};
      final doc = RuntimeDocument(
        RuntimeInput((source: source, normalized: normal), {}, 'p'),
        inherited,
        inherited,
        {},
        true,
        true,
      );
      FieldOrigin origin(String key) => fieldOrigin(doc, inherited, [key]);
      for (final key in ['a', 'b', 'c', 'd']) {
        expect(origin(key), FieldOrigin.supplied);
      }
      expect(origin('absent'), FieldOrigin.unset);
      expect(origin('foo'), FieldOrigin.normalized);
      expect(origin('etag-support'), FieldOrigin.core);
      expect(origin('ipv6'), FieldOrigin.app);
    },
  );
  test(
    'same value explicit pin survives restart and refresh, reset inherits',
    () {
      final source = <String, dynamic>{'ipv6': false};
      const scope = '1/a';
      const config = Config(currentProfileId: 1, themeProps: ThemeProps());
      final base = RuntimeDocument(
        const RuntimeInput(null, {}, scope),
        source,
        source,
        {},
        true,
        true,
      );
      final draft = RuntimeDraft(base, config)..pin(['ipv6']);
      expect(draft.dirty, true);
      final store = jsonDecode(jsonEncode(draft.proposed)) as Document;
      final doc = RuntimeDocument.compose(
        RuntimeInput(null, store, scope),
        {'ipv6': true},
        {'ipv6': true},
        true,
      );
      expect(doc.submitted['ipv6'], false);
      expect(fieldOrigin(doc, doc.submitted, ['ipv6']), FieldOrigin.local);
      final again = RuntimeDraft(doc, config.copyWith(runtimeOverrides: store))
        ..reset(['ipv6']);
      expect(again.resolved['ipv6'], true);
    },
  );
  test('named edit follows a row, not its neighbours or untouched fields', () {
    final a = {'name': 'a', 'port': 1}, b = {'name': 'b', 'port': 2};
    final source = {
      'proxies': [a, b],
    };
    final normalized = {
      'proxies': [b, a],
    };
    final store = {
      'p': makeEdits(source, {
        'proxies': [
          {...a, 'port': 3},
          b,
        ],
      }),
    };
    final doc = RuntimeDocument.compose(
      RuntimeInput((source: source, normalized: normalized), store, 'p'),
      {...normalized},
      normalized,
      true,
    );
    final live = doc.submitted;
    expect(fieldOrigin(doc, live, ['proxies', '1', 'port']), FieldOrigin.local);
    expect(
      fieldOrigin(doc, live, ['proxies', '1', 'name']),
      FieldOrigin.supplied,
    );
    expect(
      fieldOrigin(doc, live, ['proxies', '0', 'port']),
      FieldOrigin.supplied,
    );
    expect(correspondingPath(live, source, ['proxies', '1', 'port']), [
      'proxies',
      '0',
      'port',
    ]);
  });
  test('whole object YAML edits cannot discard platform guards', () {
    final base = {
      'tun': {'enable': false, 'mtu': 1200},
      'profile': {'store-selected': false},
    };
    expect(changesManagedFields(base, {...base, 'tun': null}), true);
    expect(changesManagedFields(base, {...base, 'profile': {}}), true);
    expect(
      changesManagedFields(base, {
        ...base,
        'tun': {'enable': false, 'mtu': 1500},
      }),
      false,
    );
    expect(
      changesManagedFields(base, {
        ...base,
        'rule-providers': {
          'one': {'type': 'http', 'path': 'injected'},
        },
      }),
      true,
    );
  });
  test('app template and parent override have independent source labels', () {
    final base = <String, dynamic>{
      'dns': {'enable': true, 'prefer-h3': false},
    };
    final store = {
      globalScope: {
        jsonEncode(['dns']): {'set': base['dns']},
      },
    };
    final input = RuntimeInput(
      (source: base, normalized: base),
      store,
      'p',
      template: true,
    );
    final doc = RuntimeDocument(input, base, base, {}, true, true);
    expect(fieldOrigin(doc, base, ['dns', 'prefer-h3']), FieldOrigin.global);
    final doc2 = RuntimeDocument(
      RuntimeInput(input.parts, {}, 'p', template: true),
      base,
      base,
      {},
      true,
      true,
    );
    expect(
      fieldOrigin(doc2, base, ['dns', 'prefer-h3']),
      FieldOrigin.dnsPreset,
    );
  });
}
