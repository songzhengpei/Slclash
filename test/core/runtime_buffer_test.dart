import 'dart:convert';
import 'dart:typed_data';
import 'package:fl_clash/core/runtime_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'large snapshots cross the bridge in bounded independent messages',
    () async {
      final data = utf8.encode('合成文档🇨🇳' * 92000);
      final chunks = <String, BytesBuilder>{};
      Future<String> send(String packet) async {
        expect(packet.length, lessThan(66 * 1024));
        final parts = packet.split('/');
        expect(parts.first, '@preview');
        final bytes = chunks.putIfAbsent(parts[1], BytesBuilder.new);
        expect(int.parse(parts[2]), bytes.length);
        expect(int.parse(parts[3]), data.length);
        bytes.add(base64Decode(parts.skip(4).join('/')));
        return '';
      }

      Future<int> consume(String ticket) async {
        final bytes = chunks[ticket.split('/')[1]]!.toBytes();
        expect(bytes.length, data.length);
        expect(base64Encode(bytes), base64Encode(data));
        return bytes.length;
      }

      final results = await Future.wait([
        for (int i = 0; i < 2; i++)
          withRuntimeBuffer(data, send: send, consume: consume),
      ]);
      expect(results, [data.length, data.length]);
      expect(chunks, hasLength(2));
    },
  );
  test(
    'failed upload cancels only its own ticket and never consumes',
    () async {
      final packets = <String>[];
      await expectLater(
        withRuntimeBuffer(
          [1],
          send: (s) async {
            packets.add(s);
            return 'failed';
          },
          consume: (_) async => fail('unexpected read'),
        ),
        throwsStateError,
      );
      expect(
        packets.last,
        '${packets.first.split('/').take(2).join('/')}/abort',
      );
    },
  );
}
