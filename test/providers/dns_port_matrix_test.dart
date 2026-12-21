import 'dart:convert';

import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/views/config/dns_review.dart';
import 'package:fl_clash/views/config/listener_risk.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mihomo/runtime_document_test.dart' show materialize;

const _scope = '42/owner';

Future<RuntimeDocument> _compose(
  Document source,
  Document store, {
  bool append = false,
}) async {
  late RuntimeDocument doc;
  final override = useDnsTemplate(store, _scope, false);
  await makeRealProfileTask(
    MakeRealProfileState(
      profilesPath: 'fixture/profiles',
      profileId: 42,
      rawConfig: source,
      realPatchConfig: PatchClashConfig(
        dns: dnsTemplate(store, _scope, const Dns()),
      ),
      overrideDns: override,
      appendSystemDns: append,
      proxyGroups: [],
      rules: [],
      addedRules: [],
      defaultUA: 'fixture',
    ),
    input: RuntimeInput(
      (source: source, normalized: source),
      store,
      _scope,
      template: override,
    ),
    onDocument: (value) => doc = value,
  );
  return doc;
}

void main() {
  for (final core in [false, true]) {
    for (final requested in [false, true]) {
      for (final vpn in [false, true]) {
        test('IPv6 core=$core DNS=$requested Android=$vpn', () async {
          final src = {
            'ipv6': core,
            'dns': {
              'enable': true,
              'ipv6': requested,
              'nameserver': ['system://'],
            },
          };
          final doc = await _compose(src, {});
          final plan = settingsVpnOptions(
            Config(
              currentProfileId: 42,
              themeProps: const ThemeProps(),
              vpnProps: VpnProps(ipv6: vpn),
              patchClashConfig: projectPatch(
                doc.submitted,
                const PatchClashConfig(),
              ),
            ),
          );
          final outcome = DnsIpv6Outcome.from(doc.intent({}), doc.submitted);
          expect(outcome.core, core);
          expect(outcome.requested, requested);
          expect(outcome.expected, core && requested);
          expect(plan.ipv6, vpn);
          expect(src['dns'], {
            'enable': true,
            'ipv6': requested,
            'nameserver': ['system://'],
          });
          final enabled = doc.resolve({
            _scope: makeEdits({'ipv6': false}, {'ipv6': true}),
          });
          expect(enabled['dns']['ipv6'], requested);
        });
      }
    }
  }
  test(
    'fallback and independent append preserve one system resolver and explicit empty lists',
    () async {
      const preset = Dns(nameserver: ['system://']);
      final store = {
        dnsTemplateKey(_scope): {'preset': jsonDecode(jsonEncode(preset))},
      };
      for (final source in <Document>[
        {},
        {
          'dns': {'enable': false, 'nameserver': []},
        },
      ]) {
        for (final append in [false, true]) {
          final fallback = await _compose(source, store, append: append);
          expect(fallback.sourceDns, isFalse);
          expect(fallback.submitted['dns']['nameserver'], ['system://']);
        }
      }
      final enabled = {
        'dns': {'enable': true, 'nameserver': []},
      };
      expect(
        (await _compose(enabled, store)).submitted['dns']['nameserver'],
        isEmpty,
      );
      expect(
        (await _compose(
          enabled,
          store,
          append: true,
        )).submitted['dns']['nameserver'],
        ['system://'],
      );
    },
  );
  test(
    'global DNS leaf overrides local template. Local reset follows the global leaf.',
    () async {
      const preset = Dns(ipv6: true);
      final key = dnsTemplateKey(_scope);
      final override = makeEdits(
        {
          'dns': {'ipv6': true},
        },
        {
          'dns': {'ipv6': false},
        },
      );
      final store = {
        key: {'preset': jsonDecode(jsonEncode(preset)), 'override': true},
        globalScope: override,
      };
      final src = {
        'ipv6': true,
        'dns': {'enable': true, 'ipv6': false},
      };
      final doc = await _compose(src, store);
      expect(doc.inherited['dns']['ipv6'], true);
      expect(doc.submitted['dns']['ipv6'], false);
      final config = Config(
        currentProfileId: 42,
        themeProps: const ThemeProps(),
        runtimeOverrides: store,
      );
      final local = RuntimeDraft(doc, config)..update(dnsIpv6Path, true);
      expect(local.resolved['dns']['ipv6'], true);
      local.reset(dnsIpv6Path);
      expect(local.resolved['dns']['ipv6'], false);
      final disabled = DnsTemplateDraft(doc, config, {
        'override': false,
      }, 'off');
      expect(disabled.proposed[key]['preset'], store[key]!['preset']);
      expect(disabled.proposed[globalScope], override);
      expect(disabled.proposed[key]['override'], false);
      expect(store[key]!['override'], true);
    },
  );
  test(
    'automatic port excludes standard, DNS and independent listeners. Reset only removes the local pin.',
    () async {
      final src = <String, dynamic>{'port': 7890, 'socks-port': 7891};
      final doc = await materialize(src, {});
      expect(doc.submitted['mixed-port'], 7892);
      final draft = RuntimeDraft(
        doc,
        const Config(currentProfileId: 42, themeProps: ThemeProps()),
      );
      draft.pin(['mixed-port']);
      final pinned = draft.proposed;
      final next = await materialize({'port': 7890}, pinned);
      expect(next.submitted['mixed-port'], 7892);
      final revert = RuntimeDraft(
        next,
        draft.settings.copyWith(runtimeOverrides: pinned),
      );
      revert.reset(['mixed-port']);
      expect(revert.resolved['mixed-port'], 7891);
      final occupied = await materialize({
        ...src,
        'listeners': [
          {'type': 'http', 'port': '7892-7894'},
        ],
        'dns': {'enable': true, 'listen': '127.0.0.1:7895'},
      }, {});
      expect(occupied.submitted['mixed-port'], 7896);
      expect(() => occupied.resolve(pinned), throwsFormatException);
    },
  );
  test(
    'listener summaries distinguish scope and never reveal users or addresses',
    () {
      String english(String _, String en) => en;
      expect(
        listenerRisk({
          'type': 'http',
          'USERS': [],
          'LISTEN': '127.0.0.1',
        }, english),
        'Local only · Account authentication off',
      );
      expect(
        listenerRisk({'type': 'mixed', 'Users': [], 'USERS': []}, english),
        contains('Authentication unverified'),
      );
      for (final (host, label) in [
        (null, 'No address'),
        ('0.0.0.0', 'Wildcard'),
        ('::', 'Wildcard'),
        ('::1', 'Local only'),
        ('127.0.0.2', 'Local only'),
        ('192.0.2.1', 'Custom address'),
      ]) {
        final line = listenerRisk({
          'listen': host,
          'users': [
            {'password': 'private-marker'},
          ],
        }, english);
        expect(line, contains(label));
        expect(line, isNot(contains('private-marker')));
        if (host != null) expect(line, isNot(contains(host)));
      }
    },
  );
}
