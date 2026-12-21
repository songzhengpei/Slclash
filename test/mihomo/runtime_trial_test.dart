import 'dart:convert';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/mihomo_config/structural_config_diff.dart';
import 'package:fl_clash/views/config/runtime_trial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../views/audit_screenshots.dart';
import '../views/tools_settings_test.dart' show mountTools;
import 'runtime_document_test.dart' show materialize;

const settings = Config(currentProfileId: 42, themeProps: ThemeProps());
const profiles = [
  Profile(
    id: 42,
    autoUpdateDuration: Duration.zero,
    label: 'https://example.invalid/?token=SECRET',
  ),
  Profile(id: 43, autoUpdateDuration: Duration.zero, label: 'B'),
  Profile(id: 44, autoUpdateDuration: Duration.zero, label: 'C'),
  Profile(id: 45, autoUpdateDuration: Duration.zero, label: 'D'),
];

RuntimeTrial trial(RuntimeDraft d, List<TrialImpact> impacts) => RuntimeTrial(
  sourceTicket: 2,
  store: d.proposed,
  profiles: profiles,
  guard: {},
  impacts: impacts,
  fence: null,
  kind: SettingsApplyKind.reload,
  settingsRevision: 1,
  eligible: const {1: '42/owner', 2: '43/owner'},
  requested: d.proposed,
  scope: d.scope,
);

void main() {
  test('a shared selector is checked against the actual protocol', () async {
    for (final type in ['tuic', 'hysteria2', 'trojan']) {
      final source = <String, dynamic>{
        'proxies': [
          {
            'type': type,
            'name': 'same',
            'server': 'node.invalid',
            'port': 443,
            'password': 'old',
          },
        ],
      };
      final first = RuntimeDraft(await materialize(source, {}), settings)
        ..switchScope(true)
        ..update(['proxies', '0', 'sni'], 'tls.invalid');
      final store = first.proposed;
      final second =
          RuntimeDraft(
              await materialize(source, store),
              settings.copyWith(runtimeOverrides: store),
            )
            ..switchScope(true)
            ..update(['proxies', '0', 'password'], 'local');
      expect(
        second.endpointConflicts.isNotEmpty,
        type != 'trojan',
        reason: type,
      );
      if (type != 'trojan') expect(second.proposed, store);
    }
  });

  configureAuditFonts();
  test(
    'legacy snapshot is idempotent, scoped, and cannot overwrite a later change',
    () async {
      const key = '["proxies"]';
      final old = {
        '42/owner': {
          key: {
            'nodes': {
              'a': {
                '["udp"]': {'set': true},
              },
            },
          },
        },
      };
      final d = RuntimeDraft(
        await materialize({}, old),
        settings.copyWith(runtimeOverrides: old),
      );
      final newer = {
        '42/owner': {
          key: {'version': 2, 'nodes': {}},
        },
      };
      final saved = checkpointEdits(d, newer, 0);
      expect(checkpointEdits(d, saved, 0), saved);
      expect(previousEdits(saved, '42/owner'), old);
      expect(previousEdits(saved, '42/replaced'), isNull);
      expect(
        previousEdits({
          ...saved,
          '42/owner': {
            '["port"]': {'set': 99},
          },
        }, '42/owner'),
        isNull,
      );
      d.reset();
      expect(
        checkpointEdits(d, saved, 0).containsKey(legacyCopyKey('42/owner')),
        isFalse,
      );
      d.switchScope(true);
      expect(checkpointEdits(d, {}, 2)[lastGlobalReview]['unchecked'], 2);
    },
  );
  test(
    'failed deletion restores last key even after a later scope recreation',
    () {
      const port = {
        '["mixed-port"]': {'set': 8181},
      };
      const ipv6 = {
        '["ipv6"]': {'set': true},
      };
      final original = settings.copyWith(runtimeOverrides: {'42/owner': port});
      final later = settings.copyWith(runtimeOverrides: {'42/owner': ipv6});
      final recovered = rollbackSettings(
        original,
        settings,
        later,
        newerChanges: diffStructuralChanges(
          runtimeSettings(settings),
          runtimeSettings(later),
        ),
      );
      expect(recovered.runtimeOverrides['42/owner'], {...port, ...ipv6});
    },
  );
  test(
    'first failed scope removes failed rows only and retains later identity',
    () {
      final failed = {
        '42/owner': {
          '["mixed-port"]': {'set': 999},
          '["proxies"]': {
            'version': 2,
            'nodes': {
              'A': {
                '["port"]': {'set': 42},
              },
            },
            'identities': {
              'A': {'type': 'http'},
            },
          },
        },
      };
      final updated = jsonDecode(jsonEncode(failed));
      updated['42/owner']['["ipv6"]'] = {'set': true};
      updated['42/owner']['["proxies"]']['nodes']['A']['["udp"]'] = {
        'set': true,
      };
      final result = rollbackSettingsLeaves({}, failed, updated);
      expect(result['42/owner']['["mixed-port"]'], isNull);
      expect(result['42/owner']['["proxies"]']['nodes']['A'], {
        '["udp"]': {'set': true},
      });
      expect(
        result['42/owner']['["proxies"]']['identities']['A']['type'],
        'http',
      );
      expect(result['42/owner']['["ipv6"]']['set'], isTrue);
    },
  );
  test(
    'selected sources persist and unrelated edits cannot expand recipients',
    () async {
      final draft = RuntimeDraft(await materialize({}, {}), settings)
        ..switchScope(true)
        ..update(['secret'], 'private');
      expect(needsOwnerSelection(draft), true);
      final store = draft.forRecipients({'42/owner'});
      expect(editsIn(store, globalScope), isEmpty);
      final edits = globalFor(jsonDecode(jsonEncode(store)), '42/owner');
      for (final scope in [
        '42/owner',
        '42/new-owner',
        '43/other',
        '44/future',
      ]) {
        expect(
          overlayEdits(
            {},
            edits,
            global: true,
            ownerScope: scope,
          ).containsKey('secret'),
          scope == '42/owner',
        );
      }
      final next =
          RuntimeDraft(
              await materialize({}, store),
              settings.copyWith(runtimeOverrides: store),
            )
            ..switchScope(true)
            ..update(['ipv6'], true);
      expect(needsOwnerSelection(next), false);
      next.update(['authentication'], ['a:b']);
      final other = next.forRecipients({'43/other'});
      expect(globalFor(other, '42/owner')['["secret"]']['owners'], [
        '42/owner',
      ]);
      expect(globalFor(other, '43/other')['["authentication"]']['owners'], [
        '43/other',
      ]);
      expect(
        jsonEncode(globalFor(other, '43/other')),
        isNot(contains('private')),
      );
    },
  );
  test(
    'a public change in B never receives the same named secret of A',
    () async {
      final source = <String, dynamic>{
        'proxies': [
          {
            'name': 'same',
            'server': 'localhost',
            'port': 1000,
            'type': 'http',
            'udp': false,
          },
        ],
      };
      final a = RuntimeDraft(await materialize(source, {}), settings)
        ..switchScope(true)
        ..update(['proxies', '0', 'password'], 'only-in-A');
      final store = a.forRecipients({'43/other'});
      final b =
          RuntimeDraft(
              await materialize(source, store),
              settings.copyWith(runtimeOverrides: store),
            )
            ..switchScope(true)
            ..update(['proxies', '0', 'udp'], true);
      expect(needsOwnerSelection(b), isFalse);
      expect(
        jsonEncode(globalFor(b.proposed, '42/owner')),
        isNot(contains('only-in-A')),
      );
      expect(
        jsonEncode(globalFor(b.proposed, '43/other')),
        contains('only-in-A'),
      );
      final combined = globalFor(b.proposed, '43/other');
      final effective = overlayEdits(
        source,
        combined,
        global: true,
        ownerScope: '43/other',
      );
      expect(valueAt(effective, ['proxies', '0', 'udp']), true);
      expect(valueAt(effective, ['proxies', '0', 'password']), 'only-in-A');
      // Opposite orders of entry must both leave B's intent intact.
      final portChange =
          RuntimeDraft(
              await materialize(source, store),
              settings.copyWith(runtimeOverrides: store),
            )
            ..switchScope(true)
            ..update(['proxies', '0', 'port'], 2000);
      final errors = <String>{};
      final restricted = overlayEdits(
        source,
        globalFor(portChange.proposed, '43/other'),
        ownerScope: '43/other',
        global: true,
        conflicts: errors,
      );
      expect(errors, isNotEmpty);
      expect(jsonEncode(restricted), isNot(contains('only-in-A')));
      final public = RuntimeDraft(await materialize(source, {}), settings)
        ..switchScope(true)
        ..update(['proxies', '0', 'port'], 2000);
      final second =
          RuntimeDraft(
              await materialize(source, public.proposed),
              settings.copyWith(runtimeOverrides: public.proposed),
            )
            ..switchScope(true)
            ..update(['proxies', '0', 'password'], 'new');
      expect(second.endpointConflicts, isNotEmpty);
      expect(second.proposed, public.proposed);
      final mine = a.forRecipients({'42/owner'});
      final edit =
          RuntimeDraft(
              await materialize(source, mine),
              settings.copyWith(runtimeOverrides: mine),
            )
            ..switchScope(true)
            ..update(['proxies', '0', 'udp'], true);
      expect(edit.allowsRecipient('43/other'), isFalse);
      expect(() => edit.forRecipients({'43/other'}), throwsStateError);
    },
  );
  test('tunnels warn about exposure with allow-lan off', () async {
    final before = await materialize({}, {});
    final after = await materialize({
      'tunnels': [
        {
          'network': ['tcp'],
          'address': '0.0.0.0:1234',
          'target': 'localhost:2000',
          'proxy': 'DIRECT',
        },
      ],
    }, {});
    expect(
      TrialImpact.compare(1, before, after, global: false).independent,
      isTrue,
    );
  });
  test(
    'a changed draft, profile set, revision or scope revokes approval',
    () async {
      final d = RuntimeDraft(await materialize({}, {}), settings)
        ..update(['mixed-port'], 123);
      final review = trial(d, []);
      review.verify(d, settings, profiles, 1);
      expect(
        () => review.verify(d, settings, profiles.reversed.toList(), 1),
        throwsA(isA<StaleDraft>()),
      );
      expect(
        () => review.verify(d, settings, profiles, 2),
        throwsA(isA<StaleDraft>()),
      );
      d.update(['mixed-port'], 124);
      expect(
        () => review.verify(d, settings, profiles, 1),
        throwsA(isA<StaleDraft>()),
      );
      d.switchScope(true);
      expect(
        () => review.verify(d, settings, profiles, 1),
        throwsA(isA<StaleDraft>()),
      );
    },
  );
  test(
    'local precedence and listener summaries are calculated from submitted values',
    () async {
      final local = makeEdits({}, {'mixed-port': 9123});
      final global = makeEdits({}, {'mixed-port': 9124});
      final before = await materialize({}, {'42/owner': local});
      final after = await materialize({}, {
        '42/owner': local,
        globalScope: global,
      });
      expect(
        TrialImpact.compare(1, before, after, global: true).effect,
        TrialEffect.shadowed,
      );
      final listen = await materialize({
        'listeners': [
          {
            'name': 'SECRET',
            'listen': '192.168.1.21',
            'users': [
              {'password': 'private'},
            ],
          },
        ],
      }, {});
      final servers = [
        {'name': 'SECRET', 'type': 'http'},
        {'name': 'SECRET2', 'type': 'socks', 'users': []},
        {
          'name': 'SECRET3',
          'type': 'private-type',
          'users': [
            {'password': 'private'},
          ],
        },
      ];
      final localListeners = await materialize({'listeners': servers}, {});
      final auth = await materialize({
        'listeners': servers,
        'authentication': ['fixture:local'],
      }, {});
      final preview = TrialImpact.compare(
        2,
        before,
        localListeners,
        global: true,
      );
      expect(preview.listeners, [
        {'type': 'http', 'listen': ''},
        {'type': 'socks', 'listen': '', 'users': []},
        {
          'listen': '',
          'users': [true],
        },
      ]);
      expect(
        TrialImpact.compare(2, localListeners, auth, global: true).listeners,
        [
          {'type': 'http', 'listen': ''},
        ],
      );
      final summary = TrialImpact.compare(2, before, listen, global: true);
      expect(summary.effect, TrialEffect.changed);
      expect(summary.listeners, [
        {
          'listen': 'custom',
          'users': [true],
        },
      ]);
    },
  );
  test('describes identifiers by ordinal, separates moves and leaf edits', () {
    final changes = describeNamedChanges(
      [
        {'name': 'private', 'udp': true},
        {'name': 'B'},
        {'name': 'old'},
      ],
      [
        {'name': 'B'},
        {'name': 'private', 'udp': false},
        {'name': 'new'},
      ],
      field: (_, p) => p.join('.'),
      t: (_, en) => en,
    );
    expect(changes, ['#3 Remove', '#2 → #1', '#1 → #2 udp', '#3 Add']);
  });
  for (final dark in [true, false]) {
    for (final color in [Colors.grey, Colors.blue]) {
      testWidgets('recipient selection and cancellation at 320 $dark $color', (
        tester,
      ) async {
        final d =
            RuntimeDraft(
                (await tester.runAsync(() => materialize({}, {})))!,
                settings,
              )
              ..switchScope(true)
              ..update(['secret'], 'SECRET');
        final requested = <Set<String>?>[];
        RuntimeTrial? result;
        await mountTools(
          tester,
          width: 320,
          dark: dark,
          blue: color == Colors.blue,
          scale: 1.35,
          page: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<RuntimeTrial>(
                    context: context,
                    builder: (_) => RuntimeTrialReview(
                      draft: d,
                      run: (scopes, cancelled) async {
                        requested.add(scopes);
                        return trial(
                          d,
                          scopes == null
                              ? []
                              : [
                                  const TrialImpact(1, TrialEffect.unchanged),
                                  const TrialImpact(
                                    2,
                                    TrialEffect.changed,
                                    updates: 1,
                                  ),
                                  const TrialImpact(3, TrialEffect.unchecked),
                                ],
                        );
                      },
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.textContaining('SECRET'), findsNothing);
        expect(find.text('保存修改'), findsNothing);
        await tester.ensureVisible(find.byType(Checkbox).last);
        await tester.tap(find.byType(Checkbox).last);
        await tester.pumpAndSettle();
        final tag =
            '${color == Colors.blue ? 'blue' : 'gray'}-${dark ? 'dark' : 'light'}';
        await captureAudit(tester, 'choose-$tag');
        await tester.tap(find.text('核对影响'));
        await tester.pumpAndSettle();
        expect(requested, [
          null,
          {'43/owner'},
        ]);
        expect(find.text('本次敏感修改仅用于'), findsOneWidget);
        expect(find.textContaining('SECRET'), findsNothing);
        expect(find.text('保存修改'), findsOneWidget);
        await captureAudit(tester, 'confirm-$tag');
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(result, isNull);
        expect(d.store, isEmpty);
        expect(tester.takeException(), isNull);
      });
      testWidgets('four profiles at 320, dark=$dark, color=$color', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final d = RuntimeDraft(
          (await tester.runAsync(() => materialize({}, {})))!,
          settings,
        )..switchScope(true);
        final review = trial(d, [
          const TrialImpact(1, TrialEffect.changed, updates: 2, lan: true),
          const TrialImpact(2, TrialEffect.shadowed),
          const TrialImpact(3, TrialEffect.unchecked),
          const TrialImpact(4, TrialEffect.conflict, field: 'conflict'),
        ]);
        expect(review.blocked, isTrue);
        expect(review.skipped, [3]);
        expect(reviewedLabel(review, 1), '#1');
        expect(
          () => review.verify(d, settings, profiles, 1),
          throwsA(isA<StaleDraft>()),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorSchemeSeed: color,
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
                child: AlertDialog(
                  content: SingleChildScrollView(
                    child: TrialSummary(trial: review, global: true),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.textContaining('SECRET'), findsNothing);
        expect(find.textContaining('#3'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
