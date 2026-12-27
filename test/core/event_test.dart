import 'package:fl_clash/core/event.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('core event batch parsing', () {
    test('parses a single log event payload', () {
      final logs = parseCoreEventLogs({
        'LogLevel': 'info',
        'Payload': 'single',
      });

      expect(logs.map((log) => log.payload), ['single']);
    });

    test('parses a list log event payload', () {
      final logs = parseCoreEventLogs([
        {'LogLevel': 'info', 'Payload': 'first'},
        {'LogLevel': 'warning', 'Payload': 'second'},
      ]);

      expect(logs.map((log) => log.payload), ['first', 'second']);
    });

    test('parses an items log event payload', () {
      final logs = parseCoreEventLogs({
        'items': [
          {'LogLevel': 'info', 'Payload': 'first'},
          {'LogLevel': 'error', 'Payload': 'second'},
        ],
      });

      expect(logs.map((log) => log.payload), ['first', 'second']);
    });

    test('skips malformed items while preserving valid items in a batch', () {
      final logs = parseCoreEventLogs([
        {'LogLevel': 'info', 'Payload': 'first'},
        {'LogLevel': 'info', 'Payload': 42},
        'not-a-map',
        {'LogLevel': 'error', 'Payload': 'last'},
      ]);
      expect(logs.map((log) => log.payload), ['first', 'last']);
      expect(parseCoreEventLogs(null), isEmpty);

      final requests = parseCoreEventRequests([
        {'id': 123},
        {
          'id': 'conn-1',
          'metadata': {'network': 'tcp'},
          'upload': 0,
          'download': 0,
          'start': '2026-01-01',
          'chains': ['Proxy'],
          'rule': 'DIRECT',
          'rulePayload': '',
        },
      ]);
      expect(requests.map((r) => r.id), ['conn-1']);
    });

    test('throwing CoreEventListener does not block remaining listeners', () async {
      final received = <String>[];
      final bad = _ThrowingCoreEventListener();
      final good = _RecordingCoreEventListener(received.add);
      coreEventManager.addListener(bad);
      coreEventManager.addListener(good);
      try {
        coreEventManager.sendEvent(
          const CoreEvent(type: CoreEventType.loaded, data: 'provider-a'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(received, ['provider-a']);
      } finally {
        coreEventManager.removeListener(bad);
        coreEventManager.removeListener(good);
      }
    });
  });
}

class _ThrowingCoreEventListener with CoreEventListener {
  @override
  void onLoaded(String providerName) {
    throw StateError('listener boom');
  }
}

class _RecordingCoreEventListener with CoreEventListener {
  _RecordingCoreEventListener(this._onLoaded);
  final void Function(String) _onLoaded;

  @override
  void onLoaded(String providerName) => _onLoaded(providerName);
}
