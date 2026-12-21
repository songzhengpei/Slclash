import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/http.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'proxy requests follow verified A during a pending B, then B and restored A',
    () async {
      final hits = <int>[];
      Future<int> listen() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((r) async {
          hits.add(server.port);
          await r.response.close();
        });
        return server.port;
      }

      final a = await listen(), b = await listen(), direct = await listen();
      final url = Uri.parse('http://localhost:$direct/probe');
      final config = Config(
        currentProfileId: 42,
        themeProps: const ThemeProps(),
        patchClashConfig: PatchClashConfig(mixedPort: b),
      );
      SettingsRuntimeRecord record(int port) => SettingsRuntimeRecord(
        config,
        'mixed-port: $port',
        configRevision: 'v$port',
        profileOwner: 'owner',
        document: RuntimeDocument(
          const RuntimeInput(null, {}, '42/owner'),
          {},
          {'mixed-port': port},
          {},
          false,
          false,
        ),
      );
      InspectionResult evidence(int port) => (
        InspectionStatus.received,
        {
          'live': {'mixed-port': port, 'allow-lan': false},
        },
      );
      Future<InspectionResult> Function() read = () async => evidence(a);
      final c = ProviderContainer(
        overrides: [
          ...buildConfigOverrides(config),
          isStartProvider.overrideWithValue(true),
          basicReadbackProvider.overrideWithValue((_) => read()),
        ],
      );
      globalState.container = c;
      addTearDown(() {
        c.dispose();
        settingsRuntimeRecord.value = null;
      });
      final client = FlClashHttpOverrides().createHttpClient(null);
      addTearDown(() => client.close(force: true));
      Future<void> request() async {
        final response = await (await client.getUrl(url)).close();
        await response.drain<void>();
      }

      final blocked = throwsA(isA<ProxyUnavailable>());
      await expectLater(request(), blocked);
      settingsRuntimeRecord.value = record(a);
      await request();
      expect(hits, [a]);
      read = () async => (
        InspectionStatus.received,
        <String, dynamic>{
          'live': {
            'mixed-port': a,
            'allow-lan': true,
            'bind-address': '192.0.2.1',
          },
        },
      );
      await expectLater(request(), blocked);
      read = () async => evidence(b);
      await expectLater(request(), blocked);
      read = () async => (InspectionStatus.failed, <String, dynamic>{});
      await expectLater(request(), blocked);
      final late = Completer<InspectionResult>();
      read = () => late.future;
      final pending = request();
      settingsRuntimeRecord.value = record(b);
      late.complete(evidence(a));
      await expectLater(pending, blocked);
      expect(hits, [a]);
      read = () async => evidence(b);
      await request();
      settingsRuntimeRecord.value = record(a);
      read = () async => evidence(a);
      await request();
      expect(hits, [a, b, a]);
    },
  );
  test('local, stopped and suspended keep their direct routes', () {
    for (final (start, suspended) in [
      (true, true),
      (false, false),
      (true, false),
    ]) {
      final c = ProviderContainer(
        overrides: [
          isStartProvider.overrideWithValue(start),
          suspendProvider.overrideWithValue(suspended),
        ],
      );
      globalState.container = c;
      addTearDown(c.dispose);
      String route(String host) =>
          FlClashHttpOverrides.handleFindProxy(Uri.parse('http://$host'));
      expect(route('127.0.0.1'), 'DIRECT');
      if (start && !suspended) {
        expect(
          () => route('example.invalid'),
          throwsA(isA<ProxyUnavailable>()),
        );
      } else {
        expect(route('example.invalid'), 'DIRECT');
      }
    }
  });
}
