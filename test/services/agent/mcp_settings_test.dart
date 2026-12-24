import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/services/agent/mcp_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<int> _availablePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<int> _ping(int port, [String? token]) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final request = await client.post('127.0.0.1', port, '/mcp');
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    request.headers.contentType = ContentType.json;
    request.write('{"jsonrpc":"2.0","id":1,"method":"ping"}');
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

void main() {
  late Map<String, String> disk;
  late McpSettingsStore store;
  late ProviderContainer container;
  late McpController controller;
  late ProviderSubscription<McpState> subscription;
  var writeSucceeds = true;

  setUp(() {
    writeSucceeds = true;
    disk = {};
    store = McpSettingsStore(
      read: (key) async => disk[key],
      write: (key, value) async {
        if (!writeSucceeds) return false;
        disk[key] = value;
        return true;
      },
    );
  });

  Future<void> mount({Future<List<String>> Function()? addresses}) async {
    container = ProviderContainer(
      overrides: [
        mcpSettingsStoreProvider.overrideWithValue(store),
        mcpAddressesProvider.overrideWithValue(
          addresses ?? () async => ['192.168.1.2'],
        ),
      ],
    );
    addTearDown(container.dispose);
    subscription = container.listen(mcpControllerProvider, (_, _) {});
    controller = container.read(mcpControllerProvider.notifier);
    await controller.settled;
  }

  McpState current() => container.read(mcpControllerProvider);

  test(
    'device defaults and port boundaries, no implicit write or start',
    () async {
      await mount();
      expect(current().ready, isTrue);
      expect(current().settings.toJson(), {
        'enabled': false,
        'allowLan': false,
        'port': 17899,
        'bearerToken': '',
      });
      expect(current().url, 'http://127.0.0.1:17899/mcp');
      expect(current().listeningAddress, isNull);
      expect(current().status, McpStatus.stopped);
      expect(disk, isEmpty);
      for (final value in [-1, 0, 1023, 65536]) {
        await expectLater(
          store.save(McpSettings(port: value)),
          throwsRangeError,
        );
      }
      expect(disk, isEmpty);
      for (final value in [1024, 65535]) {
        await store.save(McpSettings(port: value));
        expect((await store.load()).port, value);
      }
      expect(disk.keys.single, 'slclash_mcp_settings_v1');
      await expectLater(
        store.save(const McpSettings(bearerToken: 'abc\r\nXYZ')),
        throwsFormatException,
      );
    },
  );

  test('corrupt records fail closed even if enabled and LAN survive', () async {
    await store.save(const McpSettings());
    disk[disk.keys.single] = '{"enabled":true,"allowLan":true,"port":17899}';
    await mount();
    expect(current().settings.enabled, isFalse);
    expect(current().status, McpStatus.error);
    expect(current().listeningAddress, isNull);
    expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
    await controller.update(port: 17900);
    expect(current().status, McpStatus.stopped);
    expect((await store.load()).port, 17900);
  });

  test(
    'passwordless LAN cold start persists off until explicitly enabled',
    () async {
      final port = await _availablePort();
      final saved = McpSettings(enabled: true, allowLan: true, port: port);
      await store.save(saved);
      await mount();
      expect(current().status, McpStatus.stopped);
      expect(current().listeningAddress, isNull);
      expect(
        current().settings.toJson(),
        saved.copyWith(enabled: false).toJson(),
      );
      expect((await store.load()).toJson(), current().settings.toJson());
      expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
      await controller.update(enabled: true);
      expect(current().listeningAddress, '0.0.0.0:$port');
      expect(await _ping(port), 200);
      await controller.update(enabled: false);
    },
  );

  test('a failed cold-start reset never opens the LAN listener', () async {
    await store.save(
      const McpSettings(enabled: true, allowLan: true, port: 18412),
    );
    writeSucceeds = false;
    await mount();
    expect(current().status, McpStatus.error);
    expect(current().settings.enabled, isFalse);
    expect(current().settings.allowLan, isTrue);
    expect(current().settings.port, 18412);
    expect(current().listeningAddress, isNull);
  });

  test('authenticated LAN still restores and requires the token', () async {
    final port = await _availablePort();
    await store.save(
      McpSettings(
        enabled: true,
        allowLan: true,
        port: port,
        bearerToken: 'key',
      ),
    );
    await mount();
    expect(current().listeningAddress, '0.0.0.0:$port');
    expect(await _ping(port), 401);
    expect(await _ping(port, 'key'), 200);
    await controller.update(enabled: false);
  });

  test('client JSON omits empty headers and escapes credentials', () async {
    await mount();
    Map<String, dynamic> config([String? host]) => jsonDecode(
      controller.copyableClientConfig(hostOverride: host),
    )['mcpServers']['slclash'];
    expect(config(), {'type': 'http', 'url': 'http://127.0.0.1:17899/mcp'});
    expect(config('::1')['url'], 'http://[::1]:17899/mcp');
    await controller.update(allowLan: true);
    final preview = await container.read(mcpLanPreviewProvider.future);
    expect(config(preview.first), {
      'type': 'http',
      'url': 'http://192.168.1.2:17899/mcp',
    });
    await controller.update(bearerToken: 'a"b', port: 18999);
    expect(config('desk.local'), {
      'type': 'http',
      'url': 'http://desk.local:18999/mcp',
      'headers': {'Authorization': 'Bearer a"b'},
    });
    expect(current().status, McpStatus.stopped);
  });

  test(
    'restores opt-in, serializes token/port/LAN edits and releases the lease',
    () async {
      final port = await _availablePort();
      await store.save(McpSettings(enabled: true, port: port));
      await mount();
      expect(current().listeningAddress, '127.0.0.1:$port');
      expect(await _ping(port), 200);
      expect(CoreEventTypeLease.hasOwner(CoreEventType.log), true);

      final counts = container.listen(mcpLogCountProvider, (_, _) {});
      coreEventManager.sendEvent(
        const CoreEvent(
          type: CoreEventType.log,
          data: {'LogLevel': 'info', 'Payload': 'mcp'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(mcpLogCountProvider), 1);
      counts.close();

      await controller.update(bearerToken: 'secret');
      expect(await _ping(port), 401);
      expect(await _ping(port, 'secret'), 200);
      final next = await _availablePort();
      await Future.wait([
        controller.update(port: next),
        controller.update(allowLan: true),
        controller.update(bearerToken: 'rotated'),
      ]);
      expect(current().status, McpStatus.running);
      expect(current().listeningAddress, '0.0.0.0:$next');
      expect(current().url, 'http://192.168.1.2:$next/mcp');
      expect((await store.load()).toJson(), current().settings.toJson());
      expect(await _ping(next, 'secret'), 401);
      expect(await _ping(next, 'rotated'), 200);
      final previous = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      await previous.close();

      await controller.update(enabled: false);
      expect(current().listeningAddress, isNull);
      expect((await store.load()).enabled, isFalse);
      expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
      await controller.update(enabled: true);
      subscription.close();
      await container.pump();
      await controller.settled;
      expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
      final released = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        next,
      );
      await released.close();
    },
  );

  test(
    'occupied startup port exposes recoverable error and no log owner',
    () async {
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(busy.close);
      await store.save(
        McpSettings(enabled: true, port: busy.port, bearerToken: 'sensitive'),
      );
      await mount();
      expect(current().status, McpStatus.error);
      expect(current().error, contains('${busy.port}'));
      expect(current().error, isNot(contains('sensitive')));
      expect(current().listeningAddress, isNull);
      expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
      await controller.update(port: await _availablePort());
      expect(current().status, McpStatus.running);
      expect(current().error, isNull);
      await controller.update(enabled: false);
    },
  );

  test('failed persistence closes the old listener and allows retry', () async {
    await mount();
    final port = await _availablePort();
    await controller.update(port: port, enabled: true);
    writeSucceeds = false;
    await controller.update(bearerToken: 'test');
    expect(current().status, McpStatus.error);
    expect(current().settings.bearerToken, isEmpty);
    expect(current().listeningAddress, isNull);
    expect(CoreEventTypeLease.hasOwner(CoreEventType.log), isFalse);
    writeSucceeds = true;
    await controller.update(enabled: false);
    expect(current().status, McpStatus.stopped);
    expect((await store.load()).enabled, false);
  });

  test(
    'disabled LAN skips enumeration and invalidates in-flight address reads',
    () async {
      final old = Completer<List<String>>();
      var calls = 0;
      await store.save(
        McpSettings(allowLan: true, port: await _availablePort()),
      );
      await mount(
        addresses: () {
          calls++;
          return old.future;
        },
      );
      container.read(appForegroundProvider.notifier).set(false);
      container.read(appForegroundProvider.notifier).set(true);
      container.read(connectivityResultsProvider.notifier).set([]);
      await controller.refreshAddresses();
      expect(calls, 0);
      await controller.update(enabled: true, bearerToken: 'test');
      expect(calls, 1);
      await controller.update(enabled: false);
      old.complete(['10.1.1.1']);
      await Future<void>.delayed(Duration.zero);
      expect(current().lanIps, isEmpty);
      expect(calls, 1);
    },
  );

  test(
    'settings preview drops pending results on exit and loads fresh addresses',
    () async {
      final old = Completer<List<String>>();
      var calls = 0;
      await store.save(const McpSettings(allowLan: true));
      await mount(
        addresses: () async {
          if (++calls == 1) return old.future;
          return ['10.0.0.3'];
        },
      );
      final first = container.listen(mcpLanPreviewProvider, (_, _) {});
      expect(calls, 1);
      first.close();
      await container.pump();
      final second = container.listen(mcpLanPreviewProvider, (_, _) {});
      expect(await container.read(mcpLanPreviewProvider.future), ['10.0.0.3']);
      old.complete(['10.1.1.1']);
      await container.pump();
      expect(second.read().requireValue, ['10.0.0.3']);
      expect(current().lanIps, isEmpty);
      expect(calls, 2);
    },
  );

  test(
    'network refresh filters unusable IPs and ignores stale replies',
    () async {
      final old = Completer<List<String>>();
      var calls = 0;
      await mount(
        addresses: () async {
          if (++calls == 1) return old.future;
          return [
            '127.0.0.1',
            '0.0.0.0',
            '::1',
            'invalid',
            '10.0.0.1',
            '10.0.0.1',
          ];
        },
      );
      expect(calls, 0);
      final port = await _availablePort();
      await controller.update(
        enabled: true,
        allowLan: true,
        port: port,
        bearerToken: 'test',
      );
      container.read(appForegroundProvider.notifier).set(false);
      container.read(appForegroundProvider.notifier).set(true);
      await Future<void>.delayed(Duration.zero);
      expect(current().lanIps, ['10.0.0.1']);
      old.complete(['10.1.1.1']);
      await Future<void>.delayed(Duration.zero);
      expect(current().lanIps, ['10.0.0.1']);
      await controller.update(allowLan: false, enabled: false);
      expect(current().lanIps, isEmpty);
      expect(current().url, 'http://127.0.0.1:$port/mcp');
    },
  );
}
