import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

import 'runtime_document_test.dart' show materialize;

const config = Config(currentProfileId: 42, themeProps: ThemeProps());

void main() {
  test('null, empty, false and zero differ from a missing key', () {
    final map = {
      'nil': null,
      'empty': '',
      'off': false,
      'list': [0],
    };
    for (final path in [
      ['nil'],
      ['empty'],
      ['off'],
      ['list', '0'],
    ]) {
      expect(containsPath(map, path), isTrue);
    }
    expect(containsPath(map, ['missing']), isFalse);
    expect(containsPath(map, ['list', '1']), isFalse);
  });

  test('reading is per field, DNS parsing is distinct from runtime', () async {
    final doc = await materialize({
      'ipv6': true,
      'dns': {'enable': true, 'ipv6': true},
    }, {});
    final projection = RuntimeProjection(RuntimeDraft(doc, config));
    final snapshot = {
      'live': {'port': 0, 'allow-lan': false},
      'parsed': {
        'dns': {'ipv6': false},
      },
      'android': {'ipv6': false},
    };
    expect(
      projection.field(dnsIpv6Path, snapshot).evidence,
      RuntimeEvidence.parsed,
    );
    expect(projection.field(dnsIpv6Path, snapshot).value, false);
    expect(projection.field(['port'], snapshot).evidence, RuntimeEvidence.live);
    expect(
      projection.field(['allow-lan'], snapshot).evidence,
      RuntimeEvidence.live,
    );
    expect(
      projection.field(['ipv6'], snapshot).evidence,
      RuntimeEvidence.expected,
    );
    expect(projection.field(['ipv6'], snapshot).value, true);
  });

  test(
    'a local edit shadows a global draft, invalid draft never changes saved values',
    () async {
      final store = {
        '42/owner': makeEdits({'mode': 'rule'}, {'mode': 'direct'}),
      };
      final doc = await materialize({}, store);
      final draft = RuntimeDraft(doc, config.copyWith(runtimeOverrides: store))
        ..switchScope(true)
        ..update(['mode'], 'global');
      final projection = RuntimeProjection(draft);
      expect(draft.values['mode'], 'global');
      expect(projection.proposedIntent!['mode'], 'direct');
      expect(projection.proposed!['mode'], 'direct');
      draft.update(['mixed-port'], 70000);
      final invalid = RuntimeProjection(draft);
      expect(invalid.proposed, isNull);
      expect(invalid.saved['mixed-port'], 7890);
    },
  );

  group('readback fence', () {
    const record = SettingsRuntimeRecord(
      config,
      'mode: rule',
      configRevision: 'current',
    );
    SettingsFence sample({
      int session = 1,
      String epoch = 'a',
      String revision = 'current',
      String state = 'RUNNING',
    }) => SettingsFence(
      sessionId: session,
      state: state,
      epoch: epoch,
      configRevision: revision,
    );
    Future<InspectionResult> probe({
      SettingsFence? first,
      SettingsFence? last,
      bool wrongDigest = false,
      bool replaced = false,
      bool failure = false,
    }) {
      var requests = 0;
      var current = true;
      return verifyRuntimeReadback(
        record: record,
        fence: () async =>
            requests++ == 0 ? first ?? sample() : last ?? sample(),
        read: (digest) async {
          if (failure) throw StateError('temporary');
          if (replaced) current = false;
          return {
            'digest': wrongDigest ? 'wrong' : digest,
            'live': {'ipv6': false},
          };
        },
        isCurrent: () => current,
      );
    }

    test(
      'rejects late replies across session, epoch, revision, digest or record replacement',
      () async {
        for (final result in await Future.wait([
          probe(last: sample(session: 2)),
          probe(last: sample(epoch: 'b')),
          probe(last: sample(revision: 'other')),
          probe(first: sample(revision: 'other')),
          probe(wrongDigest: true),
          probe(replaced: true),
        ])) {
          expect(result.$1, InspectionStatus.stale);
          expect(result.$2, isEmpty);
        }
      },
    );
    test('stopped, error and valid readback are distinguishable', () async {
      expect(
        (await probe(first: sample(state: 'STOPPED'))).$1,
        InspectionStatus.stopped,
      );
      expect((await probe(failure: true)).$1, InspectionStatus.failed);
      final result = await probe();
      expect(result.$1, InspectionStatus.received);
      expect(result.$2['live']['ipv6'], isFalse);
    });
  });
}
