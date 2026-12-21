import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_defaults.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/profile_source_mutation.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../views/tools_settings_test.dart' show mountTools;

void main() {
  const cfg = Config(currentProfileId: 1, themeProps: ThemeProps());
  const a = {'name': 'a', 'type': 'direct', 'password': 'first'};
  const b = {'name': 'b', 'type': 'socks5', 'password': 'second'};
  RuntimeDraft prepare([Document? data]) {
    final base =
        data ??
        <String, dynamic>{
          'proxies': [a, b],
        };
    return RuntimeDraft(
      RuntimeDocument(
        const RuntimeInput(null, {}, '1/a'),
        base,
        base,
        {},
        false,
        true,
      ),
      cfg,
    );
  }

  test('Dart defaults are the pinned Go raw values, not the app patch', () {
    final fixture = jsonDecode(
      File('core/testdata/runtime_contract.json').readAsStringSync(),
    );
    expect(runtimeDefaults, fixture['rawDefaults']);
  });
  test(
    'reordered, removed and new rows never inherit a neighbour credential',
    () {
      for (final rows in [
        [b, a],
        [b],
        [
          {'name': 'new', 'password': 'own'},
          a,
        ],
      ]) {
        final d = prepare()
          ..update([
            'proxies',
          ], rows.map((r) => <String, dynamic>{...r}).toList());
        final password = ['proxies', '0', 'password'];
        d.reset(password);
        expect(valueAt(d.values, password), rows.first['password']);
        expect(jsonEncode(d.pending), isNot(contains('first')));
      }
    },
  );
  test(
    'global policy added to null preserves other profile policies and unknowns',
    () {
      final edits = makeEdits(
        {
          'dns': {'nameserver-policy': null},
        },
        {
          'dns': {
            'nameserver-policy': {'a.test': 'one'},
          },
        },
      );
      final b = overlayEdits({
        'dns': {
          'nameserver-policy': {'b.test': 'two'},
          'future': true,
        },
      }, edits);
      expect(b['dns'], {
        'nameserver-policy': {'a.test': 'one', 'b.test': 'two'},
        'future': true,
      });
      final clash = <String>{};
      overlayEdits(
        {
          'proxy-providers': {
            'x': {'type': 'http'},
          },
        },
        makeEdits({}, {
          'proxy-providers': {
            'x': {'type': 'file'},
          },
        }),
        conflicts: clash,
      );
      expect(clash, hasLength(1));
    },
  );
  test(
    'DNS and listener ranges reserve ports before mixed port allocation',
    () {
      final data = <String, dynamic>{
        'dns': {'enable': true, 'listen': '127.0.0.1:7890'},
        'listeners': [
          {'port': '7891-7893'},
        ],
        'mixed-port': 7890,
      };
      expect(
        () => resolveMixedPort(data, automatic: false),
        throwsFormatException,
      );
      resolveMixedPort(data, automatic: true);
      expect(data['mixed-port'], 7894);
    },
  );
  test(
    'A refresh after the last file check blocks global publication',
    () async {
      final gate = ProfileSourceMutationOwner();
      final revision = await gate.readAllCommitted((r) async => r);
      await gate.commit(gate.begin(1), () async {});
      var written = false;
      await expectLater(
        publishRuntimeEdits(gate, revision, () => written = true),
        throwsA(isA<StaleDraft>()),
      );
      expect(written, false);
    },
  );
  test(
    'failed save rolls back after editor disposal but not over a newer save',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final notifier = c.read(runtimeOverridesProvider.notifier);
      await expectLater(
        notifier.persist({'a': 1}, () async => throw StateError('failed')),
        throwsStateError,
      );
      expect(notifier.value, isEmpty);
      final gate = Completer<void>();
      final failed = notifier.persist({'a': 1}, () => gate.future);
      final notCommitted = notifier.persisted({'a': 1});
      await notifier.persist({'a': 2}, () async {});
      gate.completeError(StateError('failed'));
      await expectLater(failed, throwsStateError);
      expect(notifier.value, {'a': 2});
      expect(await notCommitted, isFalse);
      final success = Completer<void>();
      final saving = notifier.persist({'a': 3}, () => success.future);
      final gateResult = notifier.persisted({'a': 3});
      success.complete();
      await saving;
      expect(await gateResult, isTrue);
    },
  );
  for (final firstSuccess in [false, true]) {
    test(
      'delayed read and overlapping saves, first persisted=$firstSuccess',
      () async {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        final n = c.read(runtimeOverridesProvider.notifier);
        final first = Completer<void>(), second = Completer<void>();
        final one = n.persist({'a': 1}, () => first.future);
        final two = n.persist({'a': 2}, () => second.future);
        if (firstSuccess) {
          first.complete();
          await one;
        } else {
          first.completeError(StateError('first'));
          await expectLater(one, throwsStateError);
        }
        second.completeError(StateError('second'));
        await expectLater(two, throwsStateError);
        expect(await n.persisted({'a': 2}), isFalse);
        expect(n.value, firstSuccess ? {'a': 1} : {});
      },
    );
  }
  testWidgets('reordered named rows show the right expected value in details', (
    tester,
  ) async {
    final d = prepare()..update(['proxies'], [b, a]);
    await mountTools(
      tester,
      page: RuntimeView(
        preview: RuntimeInspection(d),
        initialQuery: 'proxies.0.type',
      ),
    );
    await tester.tap(find.text('socks5').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('已保存类型 · socks5'), findsOneWidget);
    expect(find.textContaining('已保存类型 · direct'), findsNothing);
  });
  testWidgets(
    'stale readback disappears from an open dialog without clearing input',
    (tester) async {
      final d = prepare({'mixed-port': 7890});
      await mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(
            d,
            readback: {
              'live': {'mixed-port': 8123},
            },
          ),
          initialQuery: 'mixed-port',
        ),
      );
      expect(find.text('运行中 · 8123'), findsOneWidget);
      await tester.tap(find.text('7890'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('详情'));
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(input, '9001');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('8123'), findsNothing);
      expect(find.text('9001'), findsOneWidget);
      expect(find.text('暂时无法确认当前状态'), findsOneWidget);
    },
  );
  testWidgets('an empty live section cannot certify runtime differences', (
    tester,
  ) async {
    final draft = prepare({'ipv6': false});
    await mountTools(
      tester,
      page: RuntimeView(
        preview: RuntimeInspection(
          draft,
          readback: const {'live': <String, dynamic>{}},
        ),
        initialFilter: RuntimeFilter.differences,
      ),
    );
    expect(find.textContaining('暂时无法确认实际使用情况。'), findsOneWidget);
    expect(find.textContaining('实际使用的值不同'), findsNothing);
  });
  for (final key in ['tls-auth', 'tls-crypt', 'tls-crypt-v2', 'obfs']) {
    testWidgets('hide $key in protocol row, dialog, and editor', (
      tester,
    ) async {
      final d = prepare({
        'proxies': [
          {
            'name': 'x',
            'type': key == 'obfs' ? 'hysteria' : 'openvpn',
            key: 'AUDIT_SECRET',
          },
        ],
      });
      await mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(d),
          initialQuery: 'proxies.0.$key',
        ),
      );
      expect(find.textContaining('AUDIT_SECRET'), findsNothing);
      await tester.tap(find.text('••••••').first);
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(input).obscureText, true);
    });
  }
}
