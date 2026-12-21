import 'dart:async';
import 'package:fl_clash/common/runtime_profile_identity.dart';
import 'package:fl_clash/models/core.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'double taps share a request while a new epoch can test the same leaf',
    () async {
      const url = 'https://example.org/test';
      const name = 'sample';
      var active = const RuntimeProfileIdentity(profileId: 4, epoch: 1);
      final calls = <Completer<Delay>>[];
      final values = <int?>[];
      Future<void> tap() => runProxyDelay(
        identity: active,
        name: name,
        url: url,
        request: (_, _) {
          final completer = Completer<Delay>();
          calls.add(completer);
          return completer.future;
        },
        publish: (identity, result) {
          if (identity != active) return false;
          values.add(result.value);
          return true;
        },
      );
      final first = tap();
      expect(tap(), same(first));
      expect(calls, hasLength(1));
      active = const RuntimeProfileIdentity(profileId: 4, epoch: 2);
      final next = tap();
      calls.last.complete(const Delay(name: name, url: url, value: 19));
      await next;
      calls.first.complete(const Delay(name: name, url: url, value: 500));
      await first;
      expect(values, [0, 0, 19]);
      final failed = tap();
      calls.last.completeError(StateError('test'));
      await failed;
      expect(values, [0, 0, 19, 0, -1]);
    },
  );
}
