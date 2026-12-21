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
}
