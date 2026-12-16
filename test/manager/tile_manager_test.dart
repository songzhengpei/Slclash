import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/plugins/tile.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _SessionListener with TileListener {
  final seen = <int>[];

  @override
  Future<void> onSync() async {
    final snapshot = await Service().getSessionSnapshot();
    seen.add(snapshot['sessionId'] as int);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('$methodChannelPrefix/service');

  test('delayed stop for A can only observe the replacement B', () async {
    final listener = _SessionListener();
    final commands = <String>[];
    Tile.instance.addListener(listener);
    messenger.setMockMethodCallHandler(channel, (call) async {
      commands.add(call.method);
      return {'sessionId': 2, 'state': 'RUNNING'};
    });
    addTearDown(() {
      Tile.instance.removeListener(listener);
      messenger.setMockMethodCallHandler(channel, null);
    });
    for (final event in ['stop', 'sync']) {
      await messenger.handlePlatformMessage(
        '$methodChannelPrefix/tile',
        const StandardMethodCodec().encodeMethodCall(MethodCall(event)),
        (_) {},
      );
    }
    expect(commands, ['getSessionSnapshot', 'getSessionSnapshot']);
    expect(listener.seen, [2, 2]);
  });

  test('a stop during profile preparation fences that start only', () async {
    final service = Service();
    var epoch = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'stopEpoch') return epoch;
      if (call.method == 'start') return call.arguments == epoch;
      fail('Unexpected command ${call.method}');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final preparing = await service.stopEpoch();
    epoch++;
    expect(await service.start(expectedStopEpoch: preparing), isFalse);
    final next = await service.stopEpoch();
    expect(await service.start(expectedStopEpoch: next), isTrue);
  });
}
