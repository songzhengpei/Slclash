import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_settings_test.dart' show mountTools;

const _ssh =
    '-----BEGIN OPENSSH PRIVATE KEY-----\r\nPRIVATE_FIXTURE\r\n-----END OPENSSH PRIVATE KEY-----\r\n';
const _pem =
    '-----BEGIN CERTIFICATE-----\nPRIVATE_CERT\n-----END CERTIFICATE-----\n';
const _path = 'files/profile keys/id_rsa';

Finder get _input => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);
Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<RuntimeDraft> _open(
  WidgetTester tester, {
  String value = '',
  bool english = false,
  bool certificate = false,
}) async {
  final key = certificate ? 'certificate' : 'private-key';
  final input = <String, dynamic>{
    'proxies': [
      {
        'type': certificate ? 'http' : 'ssh',
        'name': 'sample',
        'server': '192.0.2.10',
        'port': 22,
        if (certificate) 'tls': true,
        key: value,
      },
    ],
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
    width: 320,
    scale: 1.3,
    dark: !english,
    locale: english ? const Locale('en', 'US') : const Locale('zh', 'CN'),
    page: RuntimeView(
      initialQuery: 'proxies.0.$key',
      preview: RuntimeInspection(draft),
    ),
  );
  await _tap(
    tester,
    find
        .byWidgetPredicate((w) => w is Text && w.data == 'proxies.0.$key')
        .first,
  );
  return draft;
}

int Function() _clipboard(
  WidgetTester tester,
  FutureOr<String?> Function() read,
) {
  var count = 0;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.hasStrings') return {'value': true};
    if (call.method != 'Clipboard.getData') return null;
    count++;
    final value = await read();
    return value == null ? null : {'text': value};
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return () => count;
}

void _masked(WidgetTester tester) {
  final field = tester.widget<TextField>(_input);
  expect(field.obscureText, isTrue);
  expect(field.enableIMEPersonalizedLearning, isFalse);
  expect(field.enableSuggestions, isFalse);
  expect(find.textContaining('PRIVATE_'), findsNothing);
  expect(find.bySemanticsLabel(RegExp('PRIVATE_')), findsNothing);
}

void main() {
  for (final english in [false, true]) {
    testWidgets(
      'explicit paste keeps original newlines and masks on return · en=$english',
      (tester) async {
        final block = english ? _pem : _ssh;
        final reads = _clipboard(tester, () => block);
        final draft = await _open(
          tester,
          value: _path,
          english: english,
          certificate: english,
        );
        expect(reads(), 0);
        await _tap(tester, find.text(english ? 'Paste original' : '粘贴原文'));
        expect(reads(), 1);
        _masked(tester);
        expect(draft.dirty, isFalse);
        await _tap(tester, find.byTooltip(english ? 'Show' : '显示'));
        final visible = tester.widget<TextField>(_input);
        expect(visible.obscureText, isFalse);
        expect(visible.maxLines, greaterThan(1));
        expect(visible.controller!.text, block);
        final edited = block.replaceFirst('PRIVATE_', 'CHANGED_PRIVATE_');
        await tester.enterText(_input, edited);
        await _tap(tester, find.byTooltip(english ? 'Hide' : '隐藏'));
        _masked(tester);
        await _tap(tester, find.text(english ? 'Apply to draft' : '写入草稿'));
        final key = english ? 'certificate' : 'private-key';
        expect(draft.values['proxies'][0][key], edited);
        expect(draft.initial['proxies'][0][key], _path);
        expect(find.textContaining('PRIVATE_'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'existing PEM is unchanged on apply and cancellation isolates edits',
    (tester) async {
      final reads = _clipboard(tester, () => _pem);
      final draft = await _open(tester, value: _ssh);
      _masked(tester);
      expect(tester.widget<TextField>(_input).readOnly, isTrue);
      await _tap(tester, find.text('写入草稿'));
      expect(draft.dirty, isFalse);
      expect(draft.values['proxies'][0]['private-key'], _ssh);
      expect(reads(), 0);
      await _tap(tester, find.text('登录私钥'));
      await _tap(tester, find.text('粘贴原文'));
      _masked(tester);
      await _tap(tester, find.text('关闭'));
      expect(draft.dirty, isFalse);
      expect(draft.values['proxies'][0]['private-key'], _ssh);
    },
  );
  testWidgets(
    'ordinary keyboard paste preserves CRLF and the trailing newline',
    (tester) async {
      final reads = _clipboard(tester, () => _ssh);
      final draft = await _open(tester);
      await _tap(tester, _input);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(reads(), 1);
      _masked(tester);
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['proxies'][0]['private-key'], _ssh);
    },
  );
  testWidgets('ordinary selection menu paste preserves a certificate chain', (
    tester,
  ) async {
    final reads = _clipboard(tester, () => _pem + _pem);
    final draft = await _open(tester, certificate: true);
    await _tap(tester, _input);
    await tester.longPress(_input);
    await tester.pumpAndSettle();
    final menu = tester.widget<AdaptiveTextSelectionToolbar>(
      find.byType(AdaptiveTextSelectionToolbar),
    );
    menu.buttonItems!
        .singleWhere((e) => e.type == ContextMenuButtonType.paste)
        .onPressed!();
    await tester.pumpAndSettle();
    expect(reads(), 1);
    _masked(tester);
    await _tap(tester, find.text('写入草稿'));
    expect(draft.values['proxies'][0]['certificate'], _pem + _pem);
  });
  testWidgets(
    'IME-flattened PEM is rejected, then a path can still be edited',
    (tester) async {
      final reads = _clipboard(tester, () => _ssh);
      final draft = await _open(tester, value: _path);
      await tester.enterText(_input, _pem);
      await _tap(tester, find.text('写入草稿'));
      expect(find.textContaining('缺少换行'), findsOneWidget);
      expect(draft.dirty, isFalse);
      expect(reads(), 0);
      await tester.enterText(_input, '$_path.new');
      await _tap(tester, find.text('写入草稿'));
      expect(draft.values['proxies'][0]['private-key'], '$_path.new');
    },
  );
  testWidgets('empty and delayed clipboard responses do not overwrite edits', (
    tester,
  ) async {
    final deferred = Completer<String?>();
    var first = true;
    _clipboard(tester, () {
      if (first) {
        first = false;
        return '';
      }
      return deferred.future;
    });
    final draft = await _open(tester, value: _path);
    await _tap(tester, find.text('粘贴原文'));
    expect(tester.widget<TextField>(_input).controller!.text, _path);
    await _tap(tester, find.text('粘贴原文'));
    await tester.enterText(_input, 'updated');
    deferred.complete(_ssh);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('写入草稿'));
    expect(draft.values['proxies'][0]['private-key'], 'updated');
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'HTTP header named key cannot enable PEM paste or accept newlines',
    (tester) async {
      final doc = <String, dynamic>{
        'proxies': [
          {
            'type': 'http',
            'headers': {'key': 'value'},
          },
        ],
      };
      final spec = RuntimeFieldSpec(doc, ['proxies', '0', 'headers', 'key']);
      final control = RuntimeFieldControl(spec, 'value', (zh, en) => en);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StatefulBuilder(builder: control.build)),
        ),
      );
      expect(find.text('Paste original'), findsNothing);
      control.text = 'new\rvalue';
      expect(control.parse(), isNull);
      expect(control.error, contains('line breaks'));
      control.text = 'new';
      expect(control.parse(), 'new');
    },
  );

  test('OpenVPN keys and certificates preserve original PEM and paths', () {
    for (final key in [
      'ca',
      'cert',
      'key',
      'tls-auth',
      'tls-crypt',
      'tls-crypt-v2',
    ]) {
      for (final original in [_pem, _path]) {
        final spec = RuntimeFieldSpec(
          {
            'proxies': [
              {'type': 'openvpn', key: original},
            ],
          },
          ['proxies', '0', key],
        );
        final c = RuntimeFieldControl(spec, original, (zh, en) => en);
        expect(c.parse(), original);
        c.text = _pem.replaceAll('\n', '');
        expect(c.parse(), isNull);
        expect(c.error, contains('Missing line breaks'));
      }
    }
  });
}
