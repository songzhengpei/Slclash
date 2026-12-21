import 'dart:convert';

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

Future<void> _tap(WidgetTester tester, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

// Start from the top because switching transports can move a field from the
// schema-sorted options into the much earlier list of configured fields.
Future<void> _field(WidgetTester tester, String key) async {
  final list = find.descendant(
    of: find.byType(RuntimeProtocolEditor),
    matching: find.byType(ListView),
  );
  final scroll = find
      .descendant(of: list, matching: find.byType(Scrollable))
      .first;
  final field = find.byKey(ValueKey('protocol-field-$key'));
  if (field.hitTestable().evaluate().isEmpty) {
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(field, 280, scrollable: scroll);
    await tester.pumpAndSettle();
  }
  await _tap(tester, field);
}

Future<void> _choose(WidgetTester tester, String key, String value) async {
  await _field(tester, key);
  await _tap(tester, find.byType(DropdownButton<String>));
  await _tap(tester, find.text(value).last);
  await _tap(tester, find.text('确定'));
}

RuntimeProtocolEditor _editor(WidgetTester tester) =>
    tester.widget<RuntimeProtocolEditor>(find.byType(RuntimeProtocolEditor));

Future<RuntimeDraft> _mount(
  WidgetTester tester,
  Document input,
  List<String> path,
  String? current, {
  required bool dark,
  bool blue = false,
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
  await mountTools(
    tester,
    width: 320,
    scale: 1.3,
    dark: dark,
    blue: blue,
    page: RuntimeView(
      initialQuery: path.join('.'),
      preview: RuntimeInspection(draft),
    ),
  );
  // Private values are masked, so locate their exact rendered key instead.
  final target = current == null
      ? find.byKey(ValueKey('runtime-field-${jsonEncode(path)}'))
      : find.text(current);
  await _tap(tester, target.first);
  return draft;
}

const _jls = {
  'host': 'example.invalid',
  'username': 'PRIVATE_USER',
  'password': 'PRIVATE_PASS',
  'alpn': ['h2'],
};

void _expectPrivate() {
  expect(find.textContaining('PRIVATE_USER'), findsNothing);
  expect(find.textContaining('PRIVATE_PASS'), findsNothing);
}

void main() {
  configureAuditFonts();
  for (final (protocol, network, options, key, change) in [
    ('vmess', 'kcp', 'mkcp-opts', 'tti', 40),
    ('vless', 'xhttp', 'xhttp-opts', 'path', '/private-stream'),
    ('trojan', 'grpc', 'grpc-opts', 'grpc-service-name', 'fixture-service'),
  ]) {
    testWidgets(
      '$protocol $network branch survives backtracking and commits once',
      (tester) async {
        final inline = protocol == 'vless';
        final path = inline
            ? ['proxy-providers', 'sample', 'payload', '0']
            : ['proxies', '0'];
        const originalOptions = {
          'path': '/original',
          'headers': {'Authorization': 'PRIVATE_FIXTURE'},
        };
        final base = <String, dynamic>{
          'name': 'fixture',
          'type': protocol,
          'server': '192.0.2.12',
          'port': 443,
          if (protocol == 'vmess') ...{'cipher': 'auto', 'alterId': 0},
          if (protocol == 'trojan')
            'password': 'PRIVATE_PASS'
          else
            'uuid': 'd7dcb6ab-548a-4522-afc3-41f1c347fe23',
          'vendor': {'extension': 'unchanged'},
        };
        final row = <String, dynamic>{
          ...base,
          'network': 'ws',
          'ws-opts': originalOptions,
        };
        const sibling = {'type': 'direct', 'name': 'second'};
        Document document(Document first) => {
          if (inline)
            'proxy-providers': {
              'sample': {
                'type': 'inline',
                'payload': [first, sibling],
              },
            }
          else
            'proxies': [first, sibling],
        };
        final input = document(row);
        final draft = await _mount(
          tester,
          input,
          [...path, 'network'],
          'ws',
          dark: true,
          blue: inline,
        );
        expect(_editor(tester).model.path, path);
        await _field(tester, 'ws-opts');
        await _field(tester, 'path');
        await tester.enterText(find.byType(TextField).last, '/cancelled');
        await _tap(tester, find.text('确定'));
        expect(find.text('/cancelled'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_editor(tester).model.row['ws-opts'], originalOptions);
        await _choose(tester, 'network', network);
        expect(_editor(tester).model.row.containsKey('ws-opts'), isFalse);
        expect(_editor(tester).model.available(options), isTrue);
        await _field(tester, options);
        await _tap(tester, find.text('确定'));
        await _field(tester, key);
        await tester.enterText(find.byType(TextField).last, change.toString());
        await _tap(tester, find.text('确定'));
        await _tap(tester, find.text('完成'));
        expect(_editor(tester).model.row[options], {key: change});
        await _choose(tester, 'network', 'ws');
        expect(_editor(tester).model.row, row);
        await _choose(tester, 'network', network);
        final expected = {
          ...base,
          'network': network,
          options: {key: change},
        };
        expect(_editor(tester).model.row, expected);
        expect(find.textContaining('PRIVATE_FIXTURE'), findsNothing);
        expect(find.textContaining('PRIVATE_PASS'), findsNothing);
        expect(draft.dirty, isFalse);
        await _tap(tester, find.text('完成'));
        expect(draft.dirty, isTrue);
        expect(draft.values, document(expected));
        expect(
          draft.initial,
          document({...base, 'network': 'ws', 'ws-opts': originalOptions}),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'SS plugin switch isolates JLS and restores WebSocket on return',
    (tester) async {
      const shared = {
        'name': 'fixture',
        'type': 'ss',
        'server': '192.0.2.22',
        'port': 443,
        'cipher': 'aes-128-gcm',
        'password': 'PRIVATE_PASS_OUTER',
      };
      const original = {...shared, 'plugin': 'jls', 'plugin-opts': _jls};
      const updated = {
        ...shared,
        'plugin': 'v2ray-plugin',
        'plugin-opts': {'mode': 'websocket'},
      };
      final draft = await _mount(
        tester,
        {
          'proxies': [original],
        },
        ['proxies', '0', 'plugin'],
        'jls',
        dark: false,
      );
      await _choose(tester, 'plugin', 'v2ray-plugin');
      expect(_editor(tester).model.row.containsKey('plugin-opts'), isFalse);
      await _field(tester, 'plugin-opts');
      await _tap(tester, find.text('确定'));
      await _choose(tester, 'mode', 'websocket');
      expect(_editor(tester).model.row, updated);
      _expectPrivate();
      await captureAudit(tester, 'ss-websocket');
      await _tap(tester, find.text('完成'));
      await _choose(tester, 'plugin', 'jls');
      expect(_editor(tester).model.row, original);
      await _choose(tester, 'plugin', 'v2ray-plugin');
      expect(_editor(tester).model.row, updated);
      _expectPrivate();
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('完成'));
      expect(draft.values['proxies'], [updated]);
      expect(draft.initial['proxies'], [original]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Snell mode isolates credentials across nested cancel and commit',
    (tester) async {
      const shared = {
        'name': 'fixture',
        'type': 'snell',
        'server': '192.0.2.23',
        'port': 443,
        'version': 3,
        'psk': 'PRIVATE_PASS_OUTER',
      };
      const original = {
        ...shared,
        'obfs-opts': {'mode': 'jls', ..._jls},
      };
      const updated = {
        ...shared,
        'obfs-opts': {'mode': 'tls'},
      };
      final draft = await _mount(
        tester,
        {
          'proxies': [original],
        },
        ['proxies', '0', 'obfs-opts', 'mode'],
        null,
        dark: true,
      );
      expect(_editor(tester).model.path, ['proxies', '0']);
      await _field(tester, 'obfs-opts');
      _expectPrivate();
      await _choose(tester, 'mode', 'tls');
      expect(_editor(tester).model.row, updated);
      await _choose(tester, 'mode', 'jls');
      expect(_editor(tester).model.row, original);
      await _choose(tester, 'mode', 'tls');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_editor(tester).model.row, original);
      await _field(tester, 'obfs-opts');
      await _choose(tester, 'mode', 'tls');
      expect(_editor(tester).model.row, updated);
      _expectPrivate();
      await captureAudit(tester, 'snell-tls');
      await _tap(tester, find.text('完成'));
      expect(_editor(tester).model.row, updated);
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('完成'));
      expect(draft.values['proxies'], [updated]);
      expect(draft.initial['proxies'], [original]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'searching for a missing Snell block never creates it on cancel',
    (tester) async {
      final draft = await _mount(
        tester,
        {
          'proxies': [
            {
              'name': 'A',
              'type': 'snell',
              'server': '192.0.2.21',
              'port': 443,
              'psk': 'PRIVATE_PASS_OUTER',
            },
          ],
        },
        ['proxies', '0', 'obfs-opts', 'mode'],
        null,
        dark: false,
      );
      expect(_editor(tester).model.path, ['proxies', '0']);
      await _field(tester, 'obfs-opts');
      await _tap(tester, find.text('确定'));
      await _choose(tester, 'mode', 'jls');
      expect(find.textContaining('请填写'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '完成'))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_editor(tester).model.row.containsKey('obfs-opts'), isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft.values, draft.initial);
      expect(draft.dirty, isFalse);
    },
  );

  testWidgets('an alias warning preserves both the source and the draft', (
    tester,
  ) async {
    final draft = await _mount(
      tester,
      {
        'proxies': [
          {
            'name': 'A',
            'type': 'ss',
            'server': '192.0.2.21',
            'port': 443,
            'cipher': 'aes-128-gcm',
            'password': 'PRIVATE_PASS_OUTER',
            'plugin': 'jls',
            'plugin_opts': _jls,
          },
        ],
      },
      ['proxies', '0', 'type'],
      'ss',
      dark: true,
    );
    await _field(tester, 'plugin');
    expect(find.textContaining('兼容键名'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsNothing);
    _expectPrivate();
    expect(_editor(tester).model.row['plugin_opts'], _jls);
    expect(draft.dirty, isFalse);
  });
}
