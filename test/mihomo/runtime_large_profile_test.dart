import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/mihomo_config/runtime_trial.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

import 'runtime_document_test.dart' show materialize;

void main() {
  test(
    '500 nodes, 10000 rules and over 1 MiB stay intact after a leaf edit',
    () async {
      final text = '示例' * 300;
      final source = <String, dynamic>{
        'proxies': [
          for (var i = 0; i < 500; i++)
            {
              'type': 'socks5',
              'name': 'node-$i',
              'server': 'localhost',
              'port': 8000 + i,
              'udp': false,
              'password': '$text-$i',
            },
        ],
        'rules': [
          for (var i = 0; i < 9999; i++)
            'DOMAIN,fixture-$i.invalid,node-${i % 500}',
          'MATCH,DIRECT',
        ],
      };
      final bytes = utf8.encode(jsonEncode(source));
      expect(bytes.length, greaterThan(1024 * 1024));
      final before = await materialize(source, {});
      const config = Config(currentProfileId: 42, themeProps: ThemeProps());
      final timer = Stopwatch()..start();
      final d = RuntimeDraft(before, config)
        ..update(['proxies', '499', 'udp'], true);
      final projection = RuntimeProjection(d);
      final edits = d.proposed;
      timer.stop();
      expect(jsonEncode(edits), isNot(contains('示例')));
      expect(jsonEncode(edits).length, lessThan(500));
      expect(valueAt(projection.proposed, ['proxies', '499', 'udp']), true);
      final after = await materialize(source, edits);
      expect(
        TrialImpact.compare(1, before, after, global: false).effect,
        TrialEffect.changed,
      );
      expect(after.submitted['rules'], source['rules']);
      expect(utf8.encode(jsonEncode(source)), bytes);
      expect(valueAt(after.submitted, ['proxies', '498', 'udp']), false);
      expect(valueAt(after.submitted, ['proxies', '499', 'udp']), true);
      expect((after.submitted['proxies'] as List).length, 500);
      // Informational only. CI contention and host JIT are not device metrics.
      debugPrint(
        'fixture bytes ${bytes.length}, draft/projection ${timer.elapsedMilliseconds} ms',
      );
    },
  );
}
