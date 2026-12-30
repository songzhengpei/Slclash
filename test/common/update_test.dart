import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:flutter/services.dart' show MethodCall;

import 'package:fl_clash/common/update.dart';
import 'package:flutter_test/flutter_test.dart';

const _tag = 'v2.3.4';
const _name = 'SlClash-$_tag-arm64-v8a.apk';
const _base = 'https://github.com/songzhengpei/SlClash/releases';
const _url = '$_base/download/$_tag/$_name';

Map<String, dynamic> _asset() => {
  'name': _name,
  'browser_download_url': _url,
  'state': 'uploaded',
  'digest': 'sha256:${sha256.convert(utf8.encode('valid'))}',
};

Map<String, dynamic> _metadata() => {
  'tag_name': _tag,
  'html_url': '$_base/tag/$_tag',
  'draft': false,
  'prerelease': false,
  'assets': [_asset()],
  'body': '- canary',
};

class _Wire implements HttpClientAdapter {
  Map<String, dynamic> metadata = _metadata();
  int official = 200;
  List<Map<String, dynamic>>? releases;
  String? page;
  String? fragment;
  final requests = <RequestOptions>[];
  Future<String> Function(String)? transfer;
  late final updates = AndroidUpdates(
    stable: true,
    client: Dio()..httpClientAdapter = this,
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final url = options.uri.toString();
    if (url.contains('releases?per_page=')) {
      return ResponseBody.fromString(
        jsonEncode(releases),
        official,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    if (url.endsWith('/releases') || url.contains('/expanded_assets/')) {
      final text = url.endsWith('/releases') ? page : fragment;
      return ResponseBody.fromString(text ?? '', text == null ? 503 : 200);
    }
    if (url == githubUpdateApiUrl) {
      return ResponseBody.fromString(
        jsonEncode(metadata),
        official,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(await transfer!(url), 200);
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingClient implements HttpClient {
  bool strict = false;
  @override
  set badCertificateCallback(
    bool Function(X509Certificate, String, int)? callback,
  ) {
    strict = callback == null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(invocation.memberName.toString());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'update client clears the inherited permissive certificate callback',
    () {
      final client = _RecordingClient();
      HttpOverrides.runZoned(
        () {
          expect(createUpdateHttpClient(), same(client));
          expect(client.strict, isTrue);
        },
        createHttpClient: (_) =>
            client..badCertificateCallback = (_, _, _) => true,
      );
    },
  );

  test(
    'official metadata binds repository, stable channel and exact arm64 APK',
    () async {
      final wire = _Wire();
      final update = await wire.updates.check('2.2.6');
      expect(update.status, UpdateStatus.available);
      expect(update.apk!.url, _url);
      expect(update.apk!.versionName, '2.3.4');
      expect(
        update.apk!.sha256,
        sha256.convert(utf8.encode('valid')).toString(),
      );
      expect(wire.requests.single.followRedirects, isFalse);
      expect((await wire.updates.check('2.3.4')).status, UpdateStatus.current);
      expect((await wire.updates.check('3.0.0')).status, UpdateStatus.current);

      for (final extra in [
        {'prerelease': true},
        {'draft': true},
        {'tag_name': 'v2.3.4-beta'},
        {'html_url': 'https://example.org/tag/$_tag'},
        {'tag_name': 'v2.3.5'},
      ]) {
        wire.metadata = {..._metadata(), ...extra};
        expect((await wire.updates.check('2.0.0')).status, UpdateStatus.failed);
      }
      for (final assets in [
        [],
        [_asset(), _asset()],
        [
          {..._asset(), 'name': 'x86.apk'},
        ],
        [
          {..._asset(), 'name': '../$_name'},
        ],
        [
          {..._asset(), 'state': 'open'},
        ],
        [
          {..._asset(), 'digest': null},
        ],
        [
          {..._asset(), 'digest': 'sha256:abc'},
        ],
        [
          {..._asset(), 'browser_download_url': '$_url?redirect=1'},
        ],
        [
          {
            ..._asset(),
            'browser_download_url': _url.replaceAll('songzhengpei', 'other'),
          },
        ],
        [
          {
            ..._asset(),
            'browser_download_url': _url.replaceAll('v2.3.4', 'v2.3.5'),
          },
        ],
      ]) {
        wire.metadata = {..._metadata(), 'assets': assets};
        final check = await wire.updates.check('2.0.0');
        expect(check.status, UpdateStatus.manual);
        expect(check.apk, isNull);
      }
    },
  );

  test(
    'metadata failure and redirects cannot make a mirror authoritative',
    () async {
      for (final status in [302, 503]) {
        final wire = _Wire()..official = status;
        final hinted = await wire.updates.check('1.0.0');
        expect(hinted.status, UpdateStatus.failed);
        expect(hinted.body, isNull);
        expect(hinted.apk, isNull);
        expect(wire.requests.length, 2);
        expect((await wire.updates.check('3.0.0')).status, UpdateStatus.failed);
        expect(
          wire.requests.every((r) => r.uri.host.endsWith('github.com')),
          isTrue,
        );
        expect((await wire.updates.check('1.0.0')).status, UpdateStatus.failed);
      }
    },
  );

  test(
    'rate limit uses the official page and the digest on the exact APK row',
    () async {
      const root = 'https://github.com/songzhengpei/Slclash/releases';
      const path = '/songzhengpei/Slclash/releases';
      final wire = _Wire()
        ..official = 403
        ..page =
            '''<section id="release-$_tag">
        <a href="$path/tag/$_tag">Release</a>
        <div data-test-selector="body-content"><p>Android versionCode: 43</p></div>
        <include-fragment src="$root/expanded_assets/$_tag"></include-fragment>
      </section>'''
        ..fragment = '''<li><a href="$path/download/$_tag/$_name">APK</a>
        <span>${_asset()['digest']}</span></li>''';
      final result = await wire.updates.check('2.2.0');
      expect(result.apk?.versionCode, 43);
      expect(
        result.apk?.sha256,
        sha256.convert(utf8.encode('valid')).toString(),
      );
      wire.fragment = wire.fragment!.replaceFirst('<span>', '</li><li><span>');
      expect((await wire.updates.check('2.2.0')).apk, isNull);
      wire.page = wire.page!.replaceFirst(
        'Release</a>',
        'Release</a><span>Pre-release</span>',
      );
      expect((await wire.updates.check('2.2.0')).apk, isNull);
    },
  );

  test(
    'Beta offers both channels by exact code and can install either',
    () async {
      Map<String, dynamic> release(String tag, int code, bool beta) => {
        ..._metadata(),
        'tag_name': tag,
        'html_url': '$_base/tag/$tag',
        'body': 'Notes\r\nAndroid versionCode: $code\r\n',
        'prerelease': beta,
        'assets': [
          {
            ..._asset(),
            'name': _name.replaceAll(_tag, tag),
            'browser_download_url': _url.replaceAll(_tag, tag),
          },
        ],
      };
      const tag = '2026.12.25-beta';
      final wire = _Wire()
        ..releases = [
          release('2026.12.24-beta', 101, true),
          release(_tag, 104, false),
          release(tag, 103, true),
          release('2026.12.26-beta', 110, false),
          release('v2.3.5', 120, true),
          {...release('v2.3.6', 121, false), 'draft': true},
          release('2026.12.27-beta', 99, true),
        ]
        ..transfer = (_) async => 'valid';
      AndroidUpdates beta(int code) => AndroidUpdates(
        stable: false,
        installedCode: code,
        client: Dio()..httpClientAdapter = wire,
      );
      final updates = beta(100);
      final result = await updates.check('9.9.9');
      expect(result.tag, _tag);
      expect(result.apk?.versionCode, 104);
      expect(result.alternative?.tag, tag);
      expect(result.alternative?.apk?.versionName, '9.9.9');
      final cache = await Directory.systemTemp.createTemp('sl-update');
      addTearDown(() => cache.delete(recursive: true));
      for (final choice in [result, result.alternative!]) {
        expect(
          await updates.install(
            apk: choice.apk!,
            cache: cache,
            cancel: CancelToken(),
            launch: (_, apk) async => UpdateInstallOutcome.launched,
          ),
          UpdateInstallOutcome.launched,
        );
      }
      expect((await beta(103).check('9.9.9')).alternative, isNull);
      expect((await beta(104).check('9.9.9')).status, UpdateStatus.current);
      wire.releases!.add(release('2026.12.28-beta', 109, true));
      expect((await beta(103).check('9.9.9')).tag, '2026.12.28-beta');
      expect(
        await wire.updates.install(
          apk: result.alternative!.apk!,
          cache: cache,
          cancel: CancelToken(),
          launch: (_, _) async => fail('stable must reject beta'),
        ),
        UpdateInstallOutcome.rejected,
      );
    },
  );

  test(
    'stable requires increasing semantic version and installed code',
    () async {
      final wire = _Wire()..metadata['body'] = 'Android versionCode: 39';
      final updates = AndroidUpdates(
        stable: true,
        installedCode: 40,
        client: Dio()..httpClientAdapter = wire,
      );
      expect((await updates.check('2.0.0')).status, UpdateStatus.current);
      wire.metadata['body'] = 'Android versionCode: 41';
      expect((await updates.check('2.0.0')).apk?.versionCode, 41);
      expect((await updates.check('2.3.4')).status, UpdateStatus.current);
    },
  );

  test(
    'invalid hosts and reserved stable tags cannot initiate an update',
    () async {
      final wire = _Wire();
      final beta = AndroidUpdates(
        stable: false,
        client: Dio()..httpClientAdapter = wire,
      );
      expect((await beta.check('2.0.0')).status, UpdateStatus.manual);
      wire.metadata = {
        'tag_name': 'v10.0.0',
        'draft': false,
        'prerelease': false,
        'html_url': '$_base/tag/v10.0.0',
      };
      expect((await wire.updates.check('9.9.9')).status, UpdateStatus.manual);
      expect(wire.requests, isEmpty);
      wire.metadata = {
        ..._metadata(),
        'tag_name': 'v9.9.9',
        'html_url': '$_base/tag/v9.9.9',
        'assets': [
          {
            ..._asset(),
            'name': _name.replaceFirst(_tag, 'v9.9.9'),
            'browser_download_url': _url.replaceAll(_tag, 'v9.9.9'),
          },
        ],
      };
      expect((await wire.updates.check('2.0.0')).status, UpdateStatus.failed);
    },
  );

  group('download and native handoff', () {
    late Directory root;
    late _Wire wire;
    late AndroidUpdateApk apk;
    late CancelToken cancel;
    late List<String> launches;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('release-check');
      wire = _Wire();
      apk = (await wire.updates.check('1.2.3')).apk!;
      wire.requests.clear();
      cancel = CancelToken();
      launches = [];
    });
    tearDown(() => root.delete(recursive: true));

    Future<UpdateInstallOutcome> run() => wire.updates.install(
      apk: apk,
      cache: root,
      cancel: cancel,
      launch: (path, candidate) async {
        launches.add(path);
        return UpdateInstallOutcome.launched;
      },
    );
    test(
      'wrong mirror digest falls back to official and native gets the bound fields',
      () async {
        wire.transfer = (url) async => url == _url ? 'valid' : 'incorrect';
        final plugin = App();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(plugin.methodChannel, (call) async {
          calls.add(call);
          return 'launched';
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(plugin.methodChannel, null),
        );
        final result = await wire.updates.install(
          apk: apk,
          cache: root,
          cancel: cancel,
          launch: plugin.installApk,
        );
        expect(result, UpdateInstallOutcome.launched);
        expect(
          wire.requests.map((e) => e.uri.toString()),
          githubReleaseDownloadUrls(_url),
        );
        expect(calls.single.method, 'installApk');
        final args = calls.single.arguments as Map;
        expect(args['versionName'], '2.3.4');
        expect(args['sha256'], apk.sha256);
        final file = File(args['path'] as String);
        expect(file.parent.parent.path, root.path);
        expect(await file.exists(), false);
      },
    );
    test(
      'preferOfficial tries official GitHub first and falls back to mirror',
      () async {
        wire.transfer = (url) async =>
            url == githubProxyUrl(_url) ? 'valid' : 'incorrect';
        final result = await wire.updates.install(
          apk: apk,
          cache: root,
          cancel: cancel,
          preferOfficial: true,
          launch: (path, candidate) async {
            launches.add(path);
            return UpdateInstallOutcome.launched;
          },
        );
        expect(result, UpdateInstallOutcome.launched);
        expect(
          wire.requests.map((e) => e.uri.toString()).toList(),
          githubReleaseDownloadUrls(_url, preferOfficial: true),
        );
        expect(wire.requests.first.uri.host, 'github.com');
        expect(wire.requests.last.uri.host, 'gh-proxy.com');
        expect(launches.length, 1);
      },
    );
    test(
      'failed checksum never reaches installer and only owned files get removed',
      () async {
        final dir = await Directory('${root.path}/updates').create();
        final existing = await File(
          '${dir.path}/verified-abcdef.apk',
        ).writeAsString('busy');
        wire.transfer = (_) async => 'bad';
        expect(await run(), UpdateInstallOutcome.failed);
        expect(launches, isEmpty);
        expect(await existing.readAsString(), 'busy');
        expect(await dir.list().length, 1);
      },
    );
    test('cancellation and concurrent call do not retry or launch', () async {
      final started = Completer<void>();
      final pending = Completer<String>();
      wire.transfer = (_) async {
        started.complete();
        return pending.future;
      };
      final first = run();
      await started.future;
      expect(await run(), UpdateInstallOutcome.busy);
      cancel.cancel();
      pending.complete('valid');
      expect(await first, UpdateInstallOutcome.cancelled);
      expect(launches, isEmpty);
      expect(wire.requests.length, 1);
      expect(await Directory('${root.path}/updates').list().length, 0);
    });
    test(
      'native timeout cannot hold the installer gate or trigger fallback',
      () async {
        wire.transfer = (_) async => 'valid';
        final updates = AndroidUpdates(
          stable: true,
          client: Dio()..httpClientAdapter = wire,
          launchTimeout: const Duration(milliseconds: 8),
        );
        final late = Completer<UpdateInstallOutcome>();
        expect(
          await updates.install(
            apk: apk,
            cache: root,
            cancel: cancel,
            launch: (path, _) => late.future,
          ),
          UpdateInstallOutcome.unavailable,
        );
        expect(wire.requests.length, 1);
        late.complete(UpdateInstallOutcome.launched);
        expect(
          await updates.install(
            apk: apk,
            cache: root,
            cancel: CancelToken(),
            launch: (path, _) async => UpdateInstallOutcome.permissionRequired,
          ),
          UpdateInstallOutcome.permissionRequired,
        );
      },
    );
    for (final synchronous in [true, false]) {
      test('native channel error is unconfirmed (sync=$synchronous)', () async {
        wire.transfer = (_) async => 'valid';
        final outcome = await wire.updates.install(
          apk: apk,
          cache: root,
          cancel: cancel,
          launch: (path, _) {
            launches.add(path);
            final error = StateError('native channel disconnected');
            if (synchronous) throw error;
            return Future<UpdateInstallOutcome>.error(error);
          },
        );
        expect(outcome, UpdateInstallOutcome.unavailable);
        expect(launches.length, 1);
        expect(wire.requests.length, 1);
        expect(await File(launches.single).exists(), isFalse);
      });
    }
    test('native rejection cannot cause a second attempt', () async {
      wire.transfer = (_) async => 'valid';
      final outcome = await wire.updates.install(
        apk: apk,
        cache: root,
        cancel: cancel,
        launch: (path, _) async {
          launches.add(path);
          return UpdateInstallOutcome.rejected;
        },
      );
      expect(outcome, UpdateInstallOutcome.rejected);
      expect(launches.length, 1);
      expect(wire.requests.length, 1);
    });
  });
  group('githubProxyUrl', () {
    test('prefixes supported GitHub HTTPS URLs', () {
      expect(
        githubProxyUrl('https://api.github.com/repos/a/b/releases/latest'),
        'https://gh-proxy.com/https://api.github.com/repos/a/b/releases/latest',
      );
      expect(
        githubProxyUrl('https://github.com/a/b/releases/download/v1/app.apk'),
        'https://gh-proxy.com/https://github.com/a/b/releases/download/v1/app.apk',
      );
    });

    test('rejects unsupported or insecure URLs', () {
      expect(githubProxyUrl('http://github.com/a/b'), isNull);
      expect(githubProxyUrl('https://example.com/app.apk'), isNull);
      expect(githubProxyUrl('not a URL'), isNull);
    });
  });

  test('download candidates prefer mirror and retain official fallback', () {
    const official =
        'https://github.com/a/b/releases/download/v1/app-arm64-v8a.apk';
    expect(githubReleaseDownloadUrls(official), [
      'https://gh-proxy.com/$official',
      official,
    ]);
  });

  test(
    'download candidates try official first when preferOfficial is true',
    () {
      const official =
          'https://github.com/a/b/releases/download/v1/app-arm64-v8a.apk';
      expect(githubReleaseDownloadUrls(official, preferOfficial: true), [
        official,
        'https://gh-proxy.com/$official',
      ]);
    },
  );

  group('githubAssetSha256', () {
    test('parses a valid GitHub asset digest', () {
      final hash = 'a' * 64;
      expect(githubAssetSha256('sha256:$hash'), hash);
    });

    test('rejects missing or malformed digests', () {
      expect(githubAssetSha256(null), isNull);
      expect(githubAssetSha256('sha512:${'a' * 64}'), isNull);
      expect(githubAssetSha256('sha256:abc'), isNull);
    });
  });

  test('verifies file SHA-256', () async {
    final directory = await Directory.systemTemp.createTemp('update-hash-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}${Platform.pathSeparator}app.apk');
    await file.writeAsString('SlClash');

    expect(
      await fileMatchesSha256(
        file.path,
        '5538b8b9bd981df507c7a62dfd0a6b134a12818a57655c5e06aa94b32c9ce6ab',
      ),
      isTrue,
    );
    expect(await fileMatchesSha256(file.path, '0' * 64), isFalse);
  });
}
