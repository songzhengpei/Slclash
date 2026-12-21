import 'dart:convert';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:flutter_test/flutter_test.dart';
import '../mihomo/runtime_document_test.dart' show materialize;

void main() {
  Document source(bool udp, {String kind = 'socks5'}) => {
    'proxies': [
      {
        'name': 'A',
        'type': kind,
        'server': '127.0.0.1',
        'port': 1080,
        'udp': udp,
      },
      {
        'name': 'B',
        'type': 'socks5',
        'server': '127.0.0.1',
        'port': 1081,
        'udp': true,
      },
    ],
  };
  test('explicit choice after upstream temporarily matches', () async {
    final edit = makeEdits(source(false), source(true));
    final store = {'42/owner': edit};
    final doc = await materialize(source(true), store);
    final next = RuntimeDraft(
      doc,
      Config(
        currentProfileId: 42,
        themeProps: const ThemeProps(),
        runtimeOverrides: store,
      ),
    );
    next.update(['proxies', '1', 'port'], 1082);
    final replay = overlayEdits(source(false), next.pending);
    expect(valueAt(replay, ['proxies', '1', 'port']), 1082);
    expect(
      valueAt(replay, ['proxies', '0', 'udp']),
      true,
      reason: 'R1: editing B must not remove the existing explicit choice on A',
    );
  });
  test('a new protocol with the same name', () {
    final edit = makeEdits(source(false), source(true));
    final issues = <String>{};
    final after = overlayEdits(
      source(false, kind: 'http'),
      edit,
      conflicts: issues,
    );
    expect(
      issues,
      isNotEmpty,
      reason: 'R2: incompatible protocol changes must request review',
    );
    expect(valueAt(after, ['proxies', '0', 'udp']), isNot(true));
  });
  test('nested list changes in named row', () {
    Document group(String member) => {
      'proxy-groups': [
        {
          'type': 'select',
          'name': 'Group',
          'proxies': [member],
        },
      ],
    };
    final edit = makeEdits(group('A'), group('B'));
    final issues = <String>{};
    final after = overlayEdits(group('C'), edit, conflicts: issues);
    expect(valueAt(after, ['proxy-groups', '0', 'proxies', '0']), 'C');
    expect(
      issues,
      isNotEmpty,
      reason: 'R3: report a nested group member conflict',
    );
  });

  test(
    'explicit pin follows the named row through reorder, restart and reset',
    () async {
      const config = Config(currentProfileId: 42, themeProps: ThemeProps());
      final d = RuntimeDraft(await materialize(source(true), {}), config)
        ..pin(['proxies', '0', 'udp']);
      final items = d.values['proxies'] as List;
      d.update(['proxies'], items.reversed.toList());
      final encoded = jsonDecode(jsonEncode(d.proposed)) as Document;
      final next = await materialize(source(false), encoded);
      final draft = RuntimeDraft(
        next,
        config.copyWith(runtimeOverrides: encoded),
      );
      expect(draft.dirty, isFalse);
      expect(valueAt(draft.values, ['proxies', '1', 'name']), 'A');
      expect(valueAt(draft.values, ['proxies', '1', 'udp']), isTrue);
      draft.reset(['proxies', '1', 'udp']);
      expect(valueAt(draft.resolved, ['proxies', '1', 'udp']), isFalse);
      expect(valueAt(draft.resolved, ['proxies', '0', 'name']), 'B');
    },
  );
  test('reset only one named pin while both equal new source', () async {
    final base = source(true);
    final first =
        RuntimeDraft(
            await materialize(base, {}),
            const Config(currentProfileId: 42, themeProps: ThemeProps()),
          )
          ..pin(['proxies', '0', 'udp'])
          ..pin(['proxies', '1', 'udp']);
    final settings = first.settings.copyWith(runtimeOverrides: first.proposed);
    final second = RuntimeDraft(
      await materialize(base, first.proposed),
      settings,
    )..reset(['proxies', '0', 'udp']);
    final upstream = source(false);
    upstream['proxies'][1]['udp'] = false;
    final replay = overlayEdits(upstream, second.pending);
    expect(valueAt(replay, ['proxies', '0', 'udp']), isFalse);
    expect(valueAt(replay, ['proxies', '1', 'udp']), isTrue);
  });
  test(
    'old unbound edits are kept but cannot silently cross a type boundary',
    () async {
      final edits = makeEdits(source(false), source(true));
      final section = edits['["proxies"]'] as Map;
      section.remove('identities');
      section.remove('version');
      final store = {'42/owner': edits};
      final doc = await materialize(source(false), store);
      expect(doc.conflicts, contains('["proxies","0","udp"]'));
      final d = RuntimeDraft(
        doc,
        Config(
          currentProfileId: 42,
          themeProps: const ThemeProps(),
          runtimeOverrides: store,
        ),
      );
      expect(d.dirty, isFalse);
      d.update(['ipv6'], true);
      expect(d.pending['["proxies"]'], section);
      d.reset(['proxies', '0', 'udp']);
      expect(d.pending.containsKey('["proxies"]'), isFalse);
    },
  );
  test(
    'a credential cannot follow a changed endpoint or a new global target',
    () {
      final original = source(false);
      final edited = source(false);
      edited['proxies'][0]['password'] = 'sentinel';
      final delta = makeEdits(original, edited);
      expect(jsonEncode(delta), isNot(contains('127.0.0.1')));
      expect(overlayEdits(original, delta), edited);
      final changed = source(false);
      changed['proxies'][0]['server'] = 'example.invalid';
      final conflicts = <String>{};
      expect(overlayEdits(changed, delta, conflicts: conflicts), changed);
      expect(conflicts, contains('["proxies","0","password"]'));
      expect(overlayEdits(original, delta, global: true), original);
    },
  );

  test('a pin cannot unquarantine a secret or point to an old index', () async {
    final changed = source(false);
    changed['proxies'][0]['password'] = 'private';
    final store = {'42/owner': makeEdits(source(false), changed)};
    final refreshed = source(false);
    refreshed['proxies'][0]['server'] = 'new.invalid';
    final d = RuntimeDraft(
      await materialize(refreshed, store),
      Config(
        currentProfileId: 42,
        themeProps: const ThemeProps(),
        runtimeOverrides: store,
      ),
    )..pin(['proxies', '0', 'udp']);
    d.values['proxies'] = (d.values['proxies'] as List).reversed.toList();
    expect(d.isPinned(['proxies', '1', 'udp']), true);
    expect(d.isPinned(['proxies', '0', 'udp']), false);
    expect(
      jsonEncode(overlayEdits(refreshed, d.pending)),
      isNot(contains('private')),
    );
  });
  test('upstream credentials cannot enter an explicitly changed transport', () {
    final edit = makeEdits(source(false), source(false, kind: 'http'));
    final upstream = source(false);
    upstream['proxies'][0]['password'] = 'new';
    final bad = <String>{};
    expect(overlayEdits(upstream, edit, conflicts: bad), upstream);
    expect(bad, isNotEmpty);
    Document provider(String type, {bool changed = false}) => {
      'proxy-providers': {
        'a.b/c': {
          'type': type,
          if (changed)
            'header': {
              'Authorization': ['private'],
            },
        },
      },
    };
    final delta = makeEdits(provider('http'), provider('file'));
    final next = provider('http', changed: true);
    expect(overlayEdits(next, delta), next);
  });

  test('reset a whole row by name, including a new insertion', () async {
    final d = RuntimeDraft(
      await materialize(source(false), {}),
      const Config(currentProfileId: 42, themeProps: ThemeProps()),
    );
    d.values['proxies'] = (d.values['proxies'] as List).reversed.toList();
    d.update(['proxies', '0', 'port'], 42);
    d.reset(['proxies', '0']);
    expect(valueAt(d.values, ['proxies', '0', 'name']), 'B');
    expect(valueAt(d.values, ['proxies', '0', 'port']), 1081);
    d.update(['proxies', '2'], {'name': 'C', 'type': 'direct'});
    d.reset(['proxies', '2']);
    expect(d.values['proxies'], hasLength(2));
  });

  test(
    'a retained deletion and colliding addition survive an unrelated edit',
    () async {
      final edited = source(false);
      edited['proxies'].removeAt(0);
      edited['proxies'].add({'name': 'C', 'type': 'direct'});
      final store = {'42/owner': makeEdits(source(false), edited)};
      final upstream = source(false);
      upstream['proxies'].removeAt(0);
      upstream['proxies'].add({'name': 'C', 'type': 'http'});
      final d = RuntimeDraft(
        await materialize(upstream, store),
        Config(
          currentProfileId: 42,
          themeProps: const ThemeProps(),
          runtimeOverrides: store,
        ),
      )..update(['proxies', '0', 'udp'], false);
      final conflicts = <String>{};
      overlayEdits(upstream, d.pending, conflicts: conflicts);
      expect(conflicts, isNotEmpty);
      final replay = overlayEdits(source(false), d.pending);
      expect(valueAt(replay, ['proxies', '0', 'name']), 'B');
      expect(valueAt(replay, ['proxies', '1', 'name']), 'C');
    },
  );

  test(
    'a skipped deletion on a protocol change stays visible after editing B',
    () async {
      final edited = source(false);
      edited['proxies'].removeAt(0);
      final store = {'42/owner': makeEdits(source(false), edited)};
      final upstream = source(false, kind: 'http');
      final d = RuntimeDraft(
        await materialize(upstream, store),
        Config(
          currentProfileId: 42,
          themeProps: const ThemeProps(),
          runtimeOverrides: store,
        ),
      )..update(['proxies', '1', 'udp'], false);
      final conflicts = <String>{};
      final out = overlayEdits(upstream, d.pending, conflicts: conflicts);
      expect(conflicts, contains('["proxies"]'));
      expect(valueAt(out, ['proxies', '0', 'name']), 'A');
      expect(valueAt(out, ['proxies', '1', 'udp']), false);
    },
  );
}
