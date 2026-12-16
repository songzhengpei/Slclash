import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/services/providers/provider_side_load.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late File file;
  final old = utf8.encode('payload:\n  - old.example\n');
  final candidate = utf8.encode('payload:\r\n  - 新.example\r\n');
  late bool current;
  late int refreshes;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('provider-import-');
    file = File('${directory.path}/provider.yaml');
    await file.writeAsBytes(old);
    current = true;
    refreshes = 0;
  });

  tearDown(() => directory.delete(recursive: true));

  Future<String?> importFile({
    List<int>? bytes,
    String? path,
    Future<String> Function(String data)? submit,
    Future<void> Function()? refresh,
  }) {
    return importProviderText(
      path: path ?? file.path,
      bytes: bytes ?? candidate,
      isCurrent: () => current,
      submit: submit ?? (_) => fail('unexpected core call'),
      refresh: refresh ?? () async => refreshes++,
    );
  }

  test(
    'unsupported input never reaches the core or replaces the file',
    () async {
      for (final bytes in <List<int>>[
        [],
        [0xff, 0x00],
        [0xef, 0xbb, 0xbf, ...candidate],
      ]) {
        expect(await importFile(bytes: bytes), isNotEmpty);
        expect(await file.readAsBytes(), old);
      }
      expect(await importFile(path: ''), isNotEmpty);
      expect(refreshes, 0);
    },
  );

  test('rejection or unconfirmed command leaves old bytes intact', () async {
    for (final error in [
      'parse failed',
      'Core did not confirm the operation',
    ]) {
      final result = await importFile(
        submit: (data) async {
          expect(await file.readAsBytes(), old);
          return error;
        },
      );
      expect(result, error);
      expect(await file.readAsBytes(), old);
    }
    expect(refreshes, 0);
  });

  test(
    'only core writes, content is unchanged through the text bridge',
    () async {
      final bytes = utf8.encode('新.example\r\n' * 10000);
      final result = await importFile(
        bytes: bytes,
        submit: (data) async {
          expect(await file.readAsBytes(), old);
          expect(utf8.encode(data), bytes);
          await file.writeAsString(data);
          return '';
        },
      );
      expect(result, '');
      expect(refreshes, 1);
      expect(await file.readAsBytes(), bytes);
    },
  );

  test('core hash hit cannot confirm a missing or damaged file', () async {
    for (final contents in <List<int>?>[
      null,
      [...candidate]..removeLast(),
      [...candidate, 0],
      [...candidate]..[0] = 0,
    ]) {
      if (contents == null) {
        await file.delete();
      } else {
        await file.writeAsBytes(contents);
      }
      expect(await importFile(submit: (_) async => ''), isNotEmpty);
      if (contents == null) {
        expect(await file.exists(), isFalse);
      } else {
        expect(await file.readAsBytes(), contents);
      }
    }
    expect(refreshes, 4);
  });

  test(
    'switch before dispatch or before reply suppresses publication',
    () async {
      current = false;
      expect(await importFile(), isNull);
      current = true;
      final reply = Completer<String>();
      final pending = importFile(submit: (_) => reply.future);
      current = false;
      reply.complete('');
      expect(await pending, isNull);
      expect(await file.readAsBytes(), old);
      expect(refreshes, 0);
    },
  );

  test('stale refresh cannot confirm an import for another profile', () async {
    final result = await importFile(
      bytes: old,
      submit: (_) async => '',
      refresh: () async {
        current = false;
      },
    );
    expect(result, isNull);
  });
}
