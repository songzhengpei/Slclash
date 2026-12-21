import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/update.dart';
import 'package:flutter_test/flutter_test.dart';

// Minimal public API records from 2026-12-21. All three predate the bound
// build code. Release notes, user data and unrelated fields are omitted.
class _GitHub implements HttpClientAdapter {
  final rows =
      (jsonDecode(
                File(
                  'test/fixtures/update_releases_without_codes.json',
                ).readAsStringSync(),
              )
              as List)
          .cast<Map<String, dynamic>>();
  final requests = <String>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add(url);
    final Object data = switch (url) {
      githubUpdateApiUrl => rows.singleWhere((r) => r['prerelease'] == false),
      betaUpdateApiUrl => rows.reversed.toList(),
      _ => throw StateError('unexpected endpoint'),
    };
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  // Use the actual publishing templates as text. Never execute a workflow,
  // invoke gh, publish a release or request an APK.
  void withTemplate({required bool beta, required int code}) {
    final row = rows.firstWhere((r) => r['prerelease'] == beta);
    final asset = (row['assets'] as List).single as Map;
    final file = beta ? 'beta' : 'release';
    final workflow = File(
      '.github/workflows/slclash-android-$file.yml',
    ).readAsLinesSync();
    final line = workflow.singleWhere(
      (s) => s.contains('printf') && s.contains('slclash-update-v1'),
    );
    final tag = row['tag_name'] as String;
    final version = beta ? '9.9.9' : tag.substring(1);
    var marker = line.substring(line.indexOf('<!--'), line.indexOf('-->') + 3);
    for (final value in [
      tag,
      version,
      '$code',
      githubAssetSha256(asset['digest'])!,
    ]) {
      marker = marker.replaceFirst('%s', value);
    }
    row['body'] = '- Update\n$marker\n';
  }
}

void main() {
  for (final hostBeta in [false, true]) {
    for (final manualSwitch in [false, true]) {
      test(
        'published records and CI template, beta=$hostBeta switch=$manualSwitch',
        () async {
          final api = _GitHub();
          final updates = AndroidUpdates(
            stable: !hostBeta,
            beta: hostBeta,
            client: Dio()..httpClientAdapter = api,
          );
          final beta = hostBeta != manualSwitch;
          Future<UpdateCheck> check(int installed) => updates.check(
            hostBeta ? '9.9.9' : '2.2.7',
            installedCode: installed,
            switchChannel: manualSwitch,
          );
          final legacy = await check(100);
          if (manualSwitch || beta) {
            expect(legacy.status, UpdateStatus.manual);
            expect(legacy.apk, isNull);
          } else {
            expect(legacy.status, UpdateStatus.available);
            expect(legacy.tag, 'v2.2.8');
            expect(legacy.apk!.code, isNull);
            expect(
              (await updates.check('2.2.8', installedCode: 101)).status,
              UpdateStatus.current,
            );
          }
          api.withTemplate(beta: beta, code: 101);
          final newer = await check(100);
          expect(newer.status, UpdateStatus.available);
          expect(newer.tag, beta ? '2026.12.20-beta' : 'v2.2.8');
          expect(newer.apk!.code, 101);
          expect(newer.apk!.crossChannel, manualSwitch);
          expect(newer.body!.trim(), '- Update');
          for (final code in [101, 102]) {
            final denied = await check(code);
            expect(
              denied.status,
              manualSwitch ? UpdateStatus.incompatible : UpdateStatus.current,
            );
            expect(denied.apk, isNull);
          }
          expect(
            api.requests,
            everyElement(beta ? betaUpdateApiUrl : githubUpdateApiUrl),
          );
        },
      );
    }
  }
}
