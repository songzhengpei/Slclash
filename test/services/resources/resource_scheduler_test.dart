import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/services/resources/resource_update_plan.dart';
import 'package:fl_clash/services/resources/resource_update_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

const _running = {'state': 'RUNNING', 'sessionId': 1, 'startedAt': 100};
const _delay = Duration(seconds: 20);

void main() {
  late ResourceUpdateBinding binding;
  late ResourceUpdateScheduler scheduler;
  late Map<String, String> data;
  late Map<String, dynamic> native;
  late int reads;
  late List<String> updates;
  late DateTime now;
  late Future<String?> Function(UpdateGeoDataParams, bool Function()) updater;
  Completer<void>? pending;
  void setupScheduler() {
    data = {};
    native = _running;
    reads = 0;
    updates = [];
    now = DateTime.utc(2026, 3, 1, 12, 0);
    pending = null;
    updater = (request, current) async {
      if (!current()) return null;
      updates.add(request.geoType);
      return '';
    };
    binding = ResourceUpdateBinding(
      plan: ResourceUpdatePlan(
        read: (key) async => data[key],
        write: (key, value) async {
          data[key] = value;
          return true;
        },
        now: () => now,
      ),
      update: (request, current) => updater(request, current),
    );
    scheduler = ResourceUpdateScheduler(
      binding: binding,
      snapshot: () async {
        reads++;
        await pending?.future;
        return native;
      },
    );
    addTearDown(scheduler.dispose);
  }

  test('migrate only exact legacy URL matches', () {
    const urls = GeoXUrl(
      geoip:
          'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat',
      mmdb: 'https://custom.test/Country.mmdb',
    );
    final migrated = migrateResourceUrls(urls);
    expect(migrated.geoip, defaultGeoXUrl.geoip);
    expect(migrated.mmdb, urls.mmdb);
    expect(migrateResourceUrls(migrated), migrated);
  });

  testWidgets('stable RUNNING waits 20 seconds once per native session pair', (
    tester,
  ) async {
    setupScheduler();
    scheduler.observe(_running);
    await tester.pump(const Duration(seconds: 19));
    scheduler.observe({..._running});
    expect(reads, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(updates, ['GEOIP', 'GEOSITE', 'MMDB', 'ASN']);
    scheduler.observe({'state': 'PAUSED'});
    scheduler.observe(_running);
    await tester.pump(_delay);
    expect(reads, 1);
    native = {..._running, 'startedAt': 101};
    scheduler.observe(native);
    await tester.pump(_delay);
    expect(reads, 2);
    expect(updates, hasLength(4));
  });

  testWidgets('stop, pause, replacement and off cancel pending work', (
    tester,
  ) async {
    setupScheduler();
    for (final state in ['STOPPED', 'PAUSED', 'STOPPING', 'STARTING']) {
      scheduler.observe(_running);
      await tester.pump(const Duration(seconds: 10));
      scheduler.observe({..._running, 'state': state});
      await tester.pump(_delay);
    }
    scheduler.observe(_running);
    await tester.pump(const Duration(seconds: 19));
    native = {..._running, 'sessionId': 2};
    scheduler.observe(native);
    await tester.pump(const Duration(seconds: 10));
    await binding.setMode('off');
    await tester.pump(_delay);
    expect(reads, 0);
    await binding.setMode('daily');
    await tester.pump(_delay);
    expect(updates, hasLength(4));
  });

  testWidgets(
    'a stale native check cannot dispatch after pause or replacement',
    (tester) async {
      setupScheduler();
      pending = Completer<void>();
      scheduler.observe(_running);
      await tester.pump(_delay);
      scheduler.observe({'state': 'PAUSED'});
      pending!.complete();
      await tester.pump();
      expect(updates, isEmpty);
      scheduler.observe(_running);
      native = {..._running, 'sessionId': 2};
      await tester.pump(_delay);
      expect(reads, 2);
      expect(updates, isEmpty);
    },
  );

  testWidgets(
    'disabled persisted schedule and incomplete native events never dispatch',
    (tester) async {
      setupScheduler();
      data['resource_auto_update_mode'] = 'off';
      await binding.refreshMode();
      scheduler.observe(_running);
      await tester.pump(_delay);
      scheduler.observe({'state': 'RUNNING', 'sessionId': 1});
      await binding.setMode('daily');
      await tester.pump(_delay);
      expect(reads, 0);
      expect(updates, isEmpty);
    },
  );

  testWidgets(
    'busy skip does not permanently lock out the session and retries once',
    (tester) async {
      setupScheduler();
      final started = Completer<void>();
      final gate = Completer<String>();
      updater = (request, current) async {
        if (!current()) return null;
        updates.add(request.geoType);
        if (request.geoType == 'MMDB' && !started.isCompleted) {
          started.complete();
          return gate.future;
        }
        return '';
      };

      final manual = binding.manual(() => true, key: 'mmdb');
      await started.future;
      scheduler.observe(_running);
      await tester.pump(_delay);
      expect(reads, 1);
      expect(updates, ['MMDB']);

      gate.complete('');
      await manual;

      await tester.pump(const Duration(seconds: 59));
      expect(reads, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(reads, 2);
      expect(updates, ['MMDB', 'GEOIP', 'GEOSITE', 'ASN']);

      // Once all resources are clean, session is marked checked.
      await tester.pump(const Duration(hours: 1));
      expect(reads, 2);
    },
  );

  testWidgets(
    'failed resource schedules bounded backoff retry and stops after recovery',
    (tester) async {
      setupScheduler();
      var failGeoip = true;
      updater = (request, current) async {
        if (!current()) return null;
        updates.add(request.geoType);
        if (request.geoType == 'GEOIP' && failGeoip) {
          return 'HTTP 503';
        }
        return '';
      };

      scheduler.observe(_running);
      await tester.pump(_delay);
      expect(reads, 1);
      expect(updates, ['GEOIP', 'GEOSITE', 'MMDB', 'ASN']);

      await tester.pump(const Duration(minutes: 14));
      expect(reads, 1);

      failGeoip = false;
      now = now.add(const Duration(minutes: 15));
      await tester.pump(const Duration(minutes: 1));
      expect(reads, 2);
      expect(updates, ['GEOIP', 'GEOSITE', 'MMDB', 'ASN', 'GEOIP']);

      await tester.pump(const Duration(hours: 2));
      expect(reads, 2);
    },
  );

  testWidgets(
    'switching mode to a non-off cadence re-checks in the same running session',
    (tester) async {
      setupScheduler();
      scheduler.observe(_running);
      await tester.pump(_delay);
      expect(reads, 1);
      expect(updates, ['GEOIP', 'GEOSITE', 'MMDB', 'ASN']);

      now = now.add(const Duration(days: 1));
      await binding.setMode('daily');
      await tester.pump(_delay);
      expect(reads, 2);
      expect(updates, hasLength(8));
    },
  );

  testWidgets('stopping session cancels pending backoff follow-up timer', (
    tester,
  ) async {
    setupScheduler();
    updater = (request, current) async {
      if (!current()) return null;
      updates.add(request.geoType);
      return request.geoType == 'GEOIP' ? 'HTTP 500' : '';
    };

    scheduler.observe(_running);
    await tester.pump(_delay);
    expect(reads, 1);

    scheduler.observe({'state': 'STOPPED'});
    now = now.add(const Duration(minutes: 20));
    await tester.pump(const Duration(minutes: 20));
    expect(reads, 1);
  });
}
