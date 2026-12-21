import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/update.dart';
import 'package:flutter_test/flutter_test.dart';

class _Releases implements HttpClientAdapter {
  final String digest = 'a' * 64;
  bool forged = false;
  bool mirrorOnly = false;
  bool noCode = false;
  int code = 101;
  final calls = <String>[];

  Map<String, dynamic> release(bool beta) {
    final tag = beta ? '2026.12.20-beta' : 'v2.2.8';
    final asset = 'SlClash-$tag-arm64-v8a.apk';
    const repo = 'https://github.com/songzhengpei/Slclash/releases';
    final identity = jsonEncode({
      'tag': tag,
      'abi': 'arm64-v8a',
      'version': beta ? '9.9.9' : '2.2.8',
      'channel': beta ? 'beta' : 'stable',
      'code': code,
      'sha256': forged ? 'f' * 64 : digest,
    });
    return {
      'tag_name': tag,
      'html_url': '$repo/tag/$tag',
      'draft': false,
      'prerelease': beta,
      'body': noCode ? '' : '- note\n<!-- slclash-update-v1 $identity -->',
      'assets': [
        {
          'name': asset,
          'digest': 'sha256:$digest',
          'state': 'uploaded',
          'browser_download_url': '$repo/download/$tag/$asset',
        },
      ],
    };
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    calls.add(url);
    final beta = url.endsWith(betaUpdateApiUrl);
    return ResponseBody.fromString(
      jsonEncode(beta ? [release(false), release(true)] : release(false)),
      mirrorOnly && !url.startsWith(githubProxyPrefix) ? 503 : 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('only declared release builds of the shared package may update', () {
    for (final env in ['stable', 'beta', '', 'qa17']) {
      for (final pkg in [
        'com.slclash.app',
        'com.slclash.app.qa17.profile',
        'com.slclash.app.dev',
      ]) {
        for (final release in [true, false]) {
          final updates = AndroidUpdates.forBuild(
            release: release,
            environment: env,
            packageName: pkg,
          );
          final official = release && pkg == 'com.slclash.app';
          expect(updates.beta, official && env == 'beta');
          expect(updates.stable, official && env == 'stable');
        }
      }
    }
  });
  for (final beta in [false, true]) {
    for (final cross in [false, true]) {
      test('host beta=$beta explicit channel switch=$cross', () async {
        final wire = _Releases();
        final updates = AndroidUpdates(
          stable: !beta,
          beta: beta,
          client: Dio()..httpClientAdapter = wire,
        );
        Future<UpdateCheck> check() => updates.check(
          beta ? '9.9.9' : '2.2.7',
          installedCode: 100,
          switchChannel: cross,
        );
        final result = await check();
        expect(
          wire.calls.single,
          beta != cross ? betaUpdateApiUrl : githubUpdateApiUrl,
        );
        expect(result.status, UpdateStatus.available);
        expect(result.apk!.code, 101);
        expect(result.apk!.crossChannel, cross);
        expect(result.body!.trim(), '- note');
        wire.code = 100;
        expect(
          (await check()).status,
          cross ? UpdateStatus.incompatible : UpdateStatus.current,
        );
        wire.code = 99;
        final older = await check();
        expect(
          older.status,
          cross ? UpdateStatus.incompatible : UpdateStatus.current,
        );
        expect(older.apk, isNull);
        wire.code = 102;
        wire.forged = true;
        expect((await check()).status, UpdateStatus.failed);
        wire.forged = false;
        wire.noCode = true;
        expect(
          (await check()).status,
          beta || cross ? UpdateStatus.manual : UpdateStatus.available,
        );
        wire.noCode = false;
        wire.mirrorOnly = true;
        final hint = await check();
        expect(hint.status, UpdateStatus.manual);
        expect(hint.apk, isNull);
      });
    }
  }
}
