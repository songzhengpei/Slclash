import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/provider_payload.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _Core extends CoreHandlerInterface {
  @override
  final completer = Completer<void>()..complete();
  late Future<Object?> Function(ActionMethod, String) request;

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async => (await request(method, data as String)) as T?;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(invocation.memberName.toString());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final card = ExternalProvider(
    name: '节',
    type: 'Proxy',
    generation: 'active',
    count: 1,
    vehicleType: 'File',
    updateAt: DateTime.utc(2026),
  );
  late _Core core;
  late Directory home;
  late Directory stage;
  setUp(() async {
    core = _Core();
    if (await stage.exists()) {
      // A previous request may leave the shared staging directory, never files.
      expect(await stage.list().toList(), isEmpty);
      await stage.delete();
    }
  });
  setUpAll(() async {
    home = await Directory.systemTemp.createTemp('provider-ipc-');
    AppPath.useDirectoryForTesting(home);
    stage = Directory(p.join(home.path, '.provider-ipc-v1'));
  });
  tearDownAll(() async {
    AppPath.resetForTesting();
    await home.delete(recursive: true);
  });
  Future<List<int>> inspect(ActionMethod method, String wire) async {
    expect(wire.length, lessThan(256));
    final file = jsonDecode(wire)['providerFile'];
    expect(file['id'], matches(RegExp(r'^[0-9a-f]{32}$')));
    final raw = await File(
      p.join(stage.path, '${file['id']}.ready'),
    ).readAsBytes();
    expect(file['length'], raw.length);
    expect(file['sha256'], sha256.convert(raw).toString());
    final end = raw.indexOf(10);
    final header = jsonDecode(utf8.decode(raw.sublist(0, end)));
    expect(header, {
      'method': method.name,
      if (method == ActionMethod.sideLoadExternalProvider) ...{
        'providerName': card.name,
        'type': card.type,
        'generation': card.generation,
      },
    });
    return raw.sublist(end + 1);
  }

  test('inline requests keep legacy text and base64 envelopes', () async {
    core.request = (method, wire) async {
      if (method == ActionMethod.normalizeProviderContent) {
        expect(wire, base64Encode([255, 1, 0]));
        return <dynamic>[];
      }
      expect(jsonDecode(wire)['data'], 'small');
      return '';
    };
    expect(
      await core.sideLoadExternalProvider(provider: card, data: 'small'),
      '',
    );
    await core.normalizeProviderContent([255, 1, 0]);
    expect(await stage.exists(), false);
  });
  test('outer escaping and non-BMP text use identity-bound tickets', () async {
    for (final value in ['🚀', '"\\' * 5000, '节' * 40000]) {
      List<int>? received;
      core.request = (method, wire) async {
        received = await inspect(method, wire);
        return '';
      };
      expect(
        await core.sideLoadExternalProvider(provider: card, data: value),
        '',
      );
      expect(utf8.decode(received!), value);
      expect(await stage.list().toList(), isEmpty);
    }
  });
  test('unconfirmed or throwing calls discard unclaimed files', () async {
    final bytes = List.filled(30000, 255);
    core.request = (method, wire) async {
      final data = await inspect(method, wire);
      if (method == ActionMethod.normalizeProviderContent) {
        expect(data, bytes);
        throw TimeoutException('test timeout');
      }
      return null;
    };
    await expectLater(
      core.normalizeProviderContent(bytes),
      throwsA(isA<TimeoutException>()),
    );
    expect(await stage.list().toList(), isEmpty);
    expect(
      await core.sideLoadExternalProvider(provider: card, data: 'a' * 40000),
      CoreCommandOutcome.unconfirmed,
    );
    expect(await stage.list().toList(), isEmpty);
  });
  test('oversized normalization does not invoke the transport', () async {
    var calls = 0;
    core.request = (method, wire) async {
      calls++;
      return <dynamic>[];
    };
    await expectLater(
      core.normalizeProviderContent(Uint8List(providerPayloadLimit + 1)),
      throwsFormatException,
    );
    expect(calls, 0);
    expect(await stage.exists(), false);
  });
}
