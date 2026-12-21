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

const _node = {'name': 'sample', 'server': '192.0.2.10'};
const _userId = 'd7dcb6ab-548a-4522-afc3-41f1c347fe23';
const _tuic = {
  ..._node,
  'type': 'tuic',
  'port': 443,
  'alpn': ['h3'],
  'congestion-controller': 'cubic',
  'token': 'PRIVATE_TOKEN',
};
const _listener = {
  'type': 'tuic',
  'name': 'local',
  'listen': '127.0.0.1',
  'port': '8443',
  'certificate': 'PRIVATE_CERT',
  'private-key': 'PRIVATE_KEY',
};
const _hy2 = {
  ..._node,
  'type': 'hysteria2',
  'password': 'PRIVATE_PW',
  'sni': 'example.invalid',
  'port': 443,
  'ports': '8443-8446',
};
const _mieru = {
  ..._node,
  'type': 'mieru',
  'transport': 'TCP',
  'username': 'PRIVATE_LOGIN',
  'password': 'PRIVATE_PW',
  'udp': false,
  'port': 443,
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
  String section = 'proxies',
  double width = 320,
  bool dark = true,
}) async {
  final input = <String, dynamic>{
    section: [row],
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
  await mountTools(
    tester,
    width: width,
    scale: width == 320 ? 1.3 : 1,
    dark: dark,
    page: RuntimeView(
      initialQuery: '$section.0.type',
      preview: RuntimeInspection(draft),
    ),
  );
  await _tap(tester, find.text(row['type'] as String).first);
  expect(find.byType(RuntimeProtocolEditor), findsOneWidget);
  return draft;
}

Finder _field(String key) => find.byKey(ValueKey('protocol-field-$key'));

Future<void> _openField(WidgetTester tester, String key) async {
  final target = _field(key);
  if (target.hitTestable().evaluate().isEmpty) {
    final scroll = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(target, 260, scrollable: scroll);
    await tester.pumpAndSettle();
  }
  await _tap(tester, target);
}

Future<void> _type(
  WidgetTester tester,
  String text, {
  bool secret = false,
  String done = '确定',
}) async {
  final input = find.byType(TextField).last;
  if (secret) expect(tester.widget<TextField>(input).obscureText, isTrue);
  await tester.enterText(input, text);
  await tester.pumpAndSettle();
  await _tap(tester, find.text(done).last);
}

Future<void> _select(WidgetTester tester, String key, String value) async {
  await _openField(tester, key);
  await _tap(tester, find.byType(DropdownButton<String>));
  await _tap(tester, find.text(value).last);
  await _tap(tester, find.text('确定'));
}

bool _ready(WidgetTester tester) =>
    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, '写入草稿'))
        .onPressed !=
    null;

Document _row(WidgetTester tester) => tester
    .widget<RuntimeProtocolEditor>(find.byType(RuntimeProtocolEditor))
    .model
    .row;

void main() {
  configureAuditFonts();
  for (final (section, data) in <(String, Document)>[
    ('proxies', _hy2),
    ('proxies', _mieru),
    ('proxies', _tuic),
    ('listeners', _listener),
  ]) {
    for (final width in [320.0, 384.0]) {
      final name = '${data['type']}-$section-${width.toInt()}';
      testWidgets('datagram layout $name', (tester) async {
        final draft = await _open(
          tester,
          data,
          section: section,
          width: width,
          dark: width == 320,
        );
        expect(find.textContaining('PRIVATE_'), findsNothing);
        expect(find.text('必填项'), findsOneWidget);
        final heading = switch ((section, data['type'])) {
          ('listeners', _) => '客户端认证',
          (_, 'tuic') => '身份验证',
          _ => '连接端口',
        };
        expect(find.text(heading), findsOneWidget);
        expect(_row(tester), data);
        expect(tester.takeException(), isNull);
        await captureAudit(tester, name);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(draft.dirty, isFalse);
        expect(draft.values[section], [data]);
      });
    }
  }

  testWidgets(
    'Hysteria2 retains the ordinary port when editing hopping ports',
    (tester) async {
      final draft = await _open(tester, {..._hy2, 'obfs': ''});
      expect(find.textContaining('至少填一项'), findsOneWidget);
      expect(_field('hop-interval'), findsOneWidget);
      await _openField(tester, 'ports');
      await _tap(tester, find.text('移除'));
      expect(_ready(tester), isTrue);
      expect(_field('hop-interval'), findsNothing);
      await _openField(tester, 'ports');
      await _type(tester, '10100-10103');
      expect(_row(tester)['port'], 443);
      expect(_field('hop-interval'), findsOneWidget);
      await _openField(tester, 'hop-interval');
      await _type(tester, '10-30');
      await _openField(tester, 'obfs');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: _field('obfs'), matching: find.text('无')),
        findsOneWidget,
      );
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['proxies'], [
        {..._hy2, 'obfs': '', 'ports': '10100-10103', 'hop-interval': '10-30'},
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Hysteria2 isolates obfuscation credentials until commit and restores on cancel',
    (tester) async {
      final source = {
        ..._hy2,
        'obfs': 'gecko',
        'obfs-password': 'PRIVATE_OBFS',
        'obfs-min-packet-size': 512,
        'obfs-max-packet-size': 1024,
        'future-extension': {'keep': true},
      };
      final draft = await _open(tester, source);
      await _select(tester, 'obfs', 'salamander');
      expect(_row(tester), {
        ..._hy2,
        'obfs': 'salamander',
        'future-extension': {'keep': true},
      });
      expect(_ready(tester), isFalse);
      await _openField(tester, 'obfs-password');
      await _type(tester, 'PRIVATE_NEW', secret: true);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await _select(tester, 'obfs', 'gecko');
      expect(_row(tester), source);
      await _select(tester, 'obfs', 'salamander');
      expect(_row(tester)['obfs-password'], 'PRIVATE_NEW');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(draft.dirty, isFalse);
      expect(draft.values['proxies'], [source]);
      await _tap(tester, find.text('hysteria2').first);
      await _select(tester, 'obfs', '无');
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['proxies'], [
        {
          ..._hy2,
          'obfs': '',
          'future-extension': {'keep': true},
        },
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mieru keeps both inputs on conflict and waits for an explicit choice',
    (tester) async {
      final draft = await _open(tester, _mieru);
      expect(find.textContaining('只能选一项'), findsOneWidget);
      await _openField(tester, 'port-range');
      await _type(tester, '10000-10012');
      expect(_ready(tester), isFalse);
      expect(_row(tester), {..._mieru, 'port-range': '10000-10012'});
      await _openField(tester, 'port');
      await _tap(tester, find.text('移除'));
      expect(_ready(tester), isTrue);
      await _select(tester, 'transport', 'UDP');
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['proxies'], [
        {..._mieru, 'port-range': '10000-10012', 'transport': 'UDP'}
          ..remove('port'),
      ]);
      expect(draft.initial['proxies'], [_mieru]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TUIC outbound switches explicitly between v4 and v5 and can follow again',
    (tester) async {
      final draft = await _open(tester, _tuic);
      expect(find.textContaining('v4 使用令牌'), findsOneWidget);
      await _openField(tester, 'token');
      await _tap(tester, find.text('移除'));
      expect(_ready(tester), isFalse);
      await _openField(tester, 'uuid');
      await _type(tester, _userId, secret: true);
      await _openField(tester, 'password');
      await _type(tester, 'PRIVATE_PW', secret: true);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      expect(find.textContaining(_userId), findsNothing);
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['proxies'], [
        {..._tuic, 'uuid': _userId, 'password': 'PRIVATE_PW'}..remove('token'),
      ]);
      await _tap(tester, find.text('tuic').first);
      await _tap(tester, find.byTooltip('整项恢复跟随'));
      await _tap(tester, find.text('恢复跟随'));
      expect(draft.values['proxies'], [_tuic]);
      expect(draft.dirty, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TUIC listener warns when empty and accepts both v4 and v5 without exposing secrets',
    (tester) async {
      final draft = await _open(tester, _listener, section: 'listeners');
      expect(find.textContaining('也无法验证客户端'), findsOneWidget);
      expect(_ready(tester), isTrue);
      expect(_row(tester), _listener);
      await _openField(tester, 'token');
      await _tap(tester, find.text('确定'));
      await _tap(tester, find.text('添加条目'));
      await _type(tester, 'PRIVATE_TOKEN', secret: true);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await _tap(tester, find.text('完成'));
      await _openField(tester, 'users');
      await _tap(tester, find.text('确定'));
      await _tap(tester, find.text('添加条目'));
      await _type(tester, _userId, secret: true, done: '下一步');
      await _type(tester, 'PRIVATE_PW', secret: true);
      expect(find.textContaining(_userId), findsNothing);
      expect(find.textContaining('PRIVATE_'), findsNothing);
      await _tap(tester, find.text('完成'));
      expect(_ready(tester), isTrue);
      expect(draft.dirty, isFalse);
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['listeners'], [
        {
          ..._listener,
          'token': ['PRIVATE_TOKEN'],
          'users': {_userId: 'PRIVATE_PW'},
        },
      ]);
      expect(draft.initial['listeners'], [_listener]);
      expect(tester.takeException(), isNull);
    },
  );
}
