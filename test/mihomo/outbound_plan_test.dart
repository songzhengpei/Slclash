import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/outbound_plan.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:flutter_test/flutter_test.dart';

import 'runtime_document_test.dart' show materialize;

const leaf = {
  'name': 'North',
  'type': 'http',
  'server': '127.0.0.1',
  'port': 1081,
};
const minimal = <String, dynamic>{
  'proxies': [leaf],
};
const complete = <String, dynamic>{
  ...minimal,
  'proxy-providers': {
    'primary': {'type': 'http', 'url': 'https://example.invalid/PRIVATE'},
  },
  'proxy-groups': [
    {
      'name': 'Main',
      'type': 'select',
      'proxies': ['Pool', 'DIRECT'],
    },
    {
      'name': 'Pool',
      'type': 'select',
      'use': ['primary'],
      'empty-fallback': 'REJECT',
    },
    {
      'name': 'Balance',
      'type': 'load-balance',
      'proxies': ['North', 'DIRECT'],
    },
  ],
  'rule-providers': {
    'local': {
      'type': 'inline',
      'behavior': 'domain',
      'payload': ['example.invalid'],
    },
  },
  'rules': ['RULE-SET,local,DIRECT', 'MATCH,Main'],
  'dns': {
    'enable': true,
    'nameserver': ['system://'],
  },
  'unknown': {'extension': true},
};
const observed = <String, dynamic>{
  'live': {'mode': 'Rule'},
  'parsedCounts': {'rules': 2},
  'outboundGroups': [
    {'members': 2, 'selected': 8},
    {'members': 1, 'dynamic': true},
    {'members': 2},
    {'members': 6, 'selected': 0},
  ],
};

Future<RuntimeDraft> outboundDraft(
  Document source, [
  Document store = const {},
]) async {
  final doc = await materialize(source, store);
  const config = Config(currentProfileId: 42, themeProps: ThemeProps());
  return RuntimeDraft(doc, config.copyWith(runtimeOverrides: store));
}

OutboundPlan _plan(
  RuntimeDraft draft, {
  Document readback = const {},
  Map<String, String> selections = const {},
}) => projectedOutbound(RuntimeProjection(draft), readback, selections)!;

void main() {
  test(
    'provider counts follow submitted keys, expire and never map to a draft',
    () async {
      final sample = <String, dynamic>{
        'ruleProviderSizes': [0, 4],
        'proxyProviderSizes': [3],
      };
      final src = {
        ...complete,
        'rule-providers': {
          for (final name in ['🪐', '\ue000'])
            name: {
              'type': 'inline',
              'behavior': 'domain',
              'payload': ['test.invalid'],
            },
        },
        'rules': ['MATCH,Main'],
      };
      final draft = await outboundDraft(src);
      final projection = RuntimeProjection(draft);
      final sizes = projection.providerSizes(sample);
      expect(sizes.forPath(['proxy-providers', 'primary']), 3);
      expect(sizes.forPath(['rule-providers', '🪐']), 4);
      expect(sizes.forPath(['rule-providers', '\ue000']), 0);
      expect(sizes.forPath(['rule-providers', '🪐', 'type']), isNull);
      expect(projection.providerSizes({}).rules, isEmpty);
      for (final invalid in [
        [],
        [1],
        [1, 2, 3],
        [-1, 0],
        [0, 0x80000000],
        ['1', 2],
        [null, 2],
        false,
      ]) {
        final next = projection.providerSizes({
          ...sample,
          'ruleProviderSizes': invalid,
        });
        expect(next.rules, isEmpty);
        expect(next.proxies, {'primary': 3});
      }
      final other = await outboundDraft({...src, 'mode': 'global'});
      expect(
        RuntimeProjection(
          other,
          confirmed: draft.document,
        ).providerSizes(sample).rules,
        isEmpty,
      );
      draft.switchScope(true);
      expect(_plan(draft, readback: sample).sizes.rules, isEmpty);
      draft.switchScope(false);
      draft.update(['mode'], 'global');
      expect(_plan(draft, readback: sample).sizes.rules, isEmpty);
    },
  );

  test(
    'minimal profile round trip is local, reversible and suspended on upstream change',
    () async {
      final original = jsonEncode(minimal);
      final draft = await outboundDraft(minimal);
      final plan = _plan(draft);
      expect(plan.sourceSpecifiesRules, isFalse);
      expect(plan.missingDefault, isTrue);
      expect(draft.dirty, isFalse);
      expect(draft.document.submitted['rules'], isEmpty);
      final other = await outboundDraft(minimal);
      expect(plan.stage(other, 'North'), isFalse);
      expect(other.dirty, isFalse);
      expect(plan.stage(draft, 'North'), isTrue);
      expect(draft.values['rules'], ['MATCH,North']);
      expect(draft.proposed.keys, ['42/owner']);
      final stored = Document.from(
        jsonDecode(jsonEncode(draft.proposed)) as Map,
      );
      final restored = await outboundDraft(minimal, stored);
      expect(_plan(restored).match, 'North');
      expect(_plan(restored).canAppend(restored), isFalse);
      expect(_plan(restored).stage(restored, null), isTrue);
      expect(restored.values['rules'], isEmpty);
      expect(restored.proposed, isEmpty);
      final updated = await outboundDraft({
        ...minimal,
        'rules': ['MATCH,DIRECT'],
      }, stored);
      expect(updated.document.conflicts, contains('["rules"]'));
      expect(_plan(updated).match, 'DIRECT');
      expect(_plan(updated).conflict, isTrue);
      expect(_plan(updated).stage(updated, 'North'), isFalse);
      expect(jsonEncode(minimal), original);
    },
  );

  test(
    'ordered rules retain precedence and reset only removes a single local MATCH',
    () async {
      final draft = await outboundDraft({
        ...minimal,
        'rules': ['DOMAIN,example.invalid,DIRECT'],
      });
      expect(_plan(draft).stage(draft, 'North'), isTrue);
      expect(draft.values['rules'], [
        'DOMAIN,example.invalid,DIRECT',
        'MATCH,North',
      ]);
      draft.update(['rules', '0'], 'DOMAIN,example.invalid,REJECT');
      expect(_plan(draft).stage(draft, null), isFalse);
      expect(draft.values['rules'].first, 'DOMAIN,example.invalid,REJECT');
    },
  );

  test(
    'direct, global, existing MATCH, unavailable routes and unknown source do not offer insertion',
    () async {
      for (final source in <Document>[
        {...minimal, 'mode': 'direct'},
        {...minimal, 'mode': 'global'},
        {
          ...minimal,
          'rules': ['MATCH'],
        },
        {
          'proxy-groups': [
            {
              'name': 'Direct only',
              'type': 'select',
              'proxies': ['DIRECT'],
            },
          ],
        },
        {
          'proxy-groups': [
            {'name': 'Empty', 'type': 'select', 'include-all': true},
          ],
        },
        {
          ...minimal,
          'rules': ['  match , DIRECT  ', 'MATCH,North'],
        },
        {
          ...minimal,
          'rules': ['MATCH,Missing'],
        },
        {
          'proxies': [
            {...leaf, 'name': 'North,South'},
            {...leaf, 'name': ' South'},
          ],
        },
        {
          'proxies': [leaf, leaf],
        },
        {
          'proxy-groups': [
            {
              'type': 'select',
              'name': 'Broken',
              'use': ['missing'],
            },
          ],
        },
        {},
      ]) {
        final draft = await outboundDraft(source);
        final plan = _plan(draft);
        expect(plan.canAppend(draft), isFalse, reason: source.toString());
        if (plan.rules?.length == 2) expect(plan.match, 'DIRECT');
        if (plan.match == 'Missing') expect(plan.matchMissing, isTrue);
      }
      final original = await outboundDraft(minimal);
      final base = original.document.inherited;
      final doc = RuntimeDocument(
        const RuntimeInput(null, {}, '42/owner'),
        base,
        base,
        {},
        false,
        false,
      );
      final unknown = RuntimeDraft(doc, original.settings);
      expect(_plan(unknown).canAppend(unknown), isFalse);
      original.switchScope(true);
      expect(_plan(original).stage(original, 'North'), isFalse);
    },
  );

  test(
    'complete profile keeps unknown keys and separates selected, dynamic and missing choices',
    () async {
      final before = jsonEncode(complete);
      final draft = await outboundDraft(complete);
      final expected = _plan(
        draft,
        selections: {'Main': 'Lost', 'Pool': 'Remote'},
      );
      expect(expected.groups.first.choiceMissing, isTrue);
      expect(expected.candidates, isNot(contains('Main')));
      expect(expected.groups[1].choiceMissing, isFalse);
      expect(expected.groups[1].dynamicMembers, isTrue);
      expect(expected.groups[1].effectiveCount, isNull);
      expect(expected.groups.last.observed, isNull);
      expect(expected.providerCount, 1);
      expect(expected.ruleProviderCount, 1);
      final live = _plan(draft, readback: observed);
      expect(live.candidates, ['Main', 'Pool', 'Balance', 'North']);
      expect(live.observedMode, 'rule');
      expect(live.parsedCount, 2);
      expect(live.groups.first.observed, 'Pool');
      expect(live.groups[1].dynamicChoice, isTrue);
      expect(live.groups[1].observed, isNull);
      expect(live.groups.last.observed, isNull);
      expect(draft.document.submitted['unknown'], complete['unknown']);
      final reordered = await outboundDraft({
        ...complete,
        'proxy-groups': (complete['proxy-groups'] as List).reversed.toList(),
      });
      final previous = RuntimeProjection(reordered, confirmed: draft.document);
      expect(
        projectedOutbound(previous, observed, {})!.groups.first.effectiveCount,
        isNull,
      );
      draft.update(['mode'], 'global');
      expect(_plan(draft, readback: observed).observedMode, isNull);
      expect(jsonEncode(complete), before);
    },
  );

  test(
    'invalid empty declarations differ from filtered groups and explicit fallback members',
    () async {
      final draft = await outboundDraft({
        'proxy-groups': [
          {'type': 'select', 'name': 'Empty', 'proxies': []},
          {
            'type': 'select',
            'name': 'Filtered',
            'include-all-proxies': true,
            'empty-fallback': 'REJECT',
          },
          {
            'type': 'select',
            'name': 'Manual',
            'proxies': ['REJECT'],
            'empty-fallback': 'REJECT',
          },
        ],
      });
      final plan = _plan(
        draft,
        readback: {
          'outboundGroups': [
            null,
            {'members': 1, 'fallbackOnly': true, 'selected': 1},
            {'members': 1, 'selected': 1},
            null,
          ],
        },
      );
      expect(plan.groups.first.empty, isTrue);
      expect(plan.groups[1].fallbackOnly, isTrue);
      expect(plan.groups[1].selectable, isFalse);
      expect(plan.groups.last.fallbackOnly, isFalse);
      expect(plan.groups.last.observed, 'REJECT');
    },
  );
}
