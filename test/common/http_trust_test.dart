import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:fl_clash/common/http.dart';
import 'package:fl_clash/common/redirect_adapter.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements HttpClientAdapter {
  _Transport(this.replies);
  final List<ResponseBody> replies;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    expect(options.followRedirects, isFalse);
    return replies.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _redirect(String target, {int status = 302}) =>
    ResponseBody.fromString(
      '',
      status,
      headers: {
        'location': [target],
      },
    );

void main() {
  test(
    'global HTTP policy rejects an untrusted TLS server and honors explicit trust',
    () async {
      final dir = await Directory.systemTemp.createTemp('slclash-tls-');
      addTearDown(() => dir.delete(recursive: true));
      final store = '${dir.path}/loopback.p12';
      final cert = '${dir.path}/loopback.pem';
      const password = 'local-test-only';
      Future<void> keytool(List<String> args) async {
        final result = await Process.run('keytool', [
          ...args,
          '-alias',
          'loopback',
          '-storetype',
          'PKCS12',
          '-keystore',
          store,
          '-storepass',
          password,
        ], workingDirectory: dir.path);
        expect(result.exitCode, 0, reason: '${result.stdout} ${result.stderr}');
      }

      await keytool([
        '-genkeypair',
        '-keyalg',
        'RSA',
        '-keysize',
        '2048',
        '-validity',
        '1',
        '-dname',
        'CN=loopback',
        '-ext',
        'SAN=ip:127.0.0.1',
      ]);
      await keytool(['-exportcert', '-rfc', '-file', cert]);
      final tls = SecurityContext()
        ..useCertificateChain(store, password: password)
        ..usePrivateKey(store, password: password);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        tls,
      );
      addTearDown(() => server.close(force: true));
      var delivered = 0;
      server.listen(
        (request) async {
          delivered++;
          await request.response.close();
        },
        onError: (Object error) {
          expect(error, isA<HandshakeException>());
        },
      );
      final uri = Uri.parse('https://127.0.0.1:${server.port}/');
      Future<int> fetch([SecurityContext? context]) async {
        final client = HttpClient(context: context);
        try {
          final response = await (await client.getUrl(uri)).close();
          await response.drain<void>();
          return response.statusCode;
        } finally {
          client.close(force: true);
        }
      }

      await HttpOverrides.runWithHttpOverrides(() async {
        await expectLater(fetch(), throwsA(isA<HandshakeException>()));
        expect(delivered, 0);
        final trusted = SecurityContext()..setTrustedCertificates(cert);
        expect(await fetch(trusted), HttpStatus.ok);
        await expectLater(fetch(), throwsA(isA<HandshakeException>()));
        expect(delivered, 1);
      }, FlClashHttpOverrides());
    },
  );

  const start = 'https://origin.example/source?token=secret';
  test(
    'same-origin headers survive, cross-origin redirects shed all custom headers and query',
    () async {
      final transport = _Transport([
        _redirect('/relative', status: 301),
        _redirect('//cdn.example/a?download=1', status: 307),
        _redirect('https://origin.example/return', status: 308),
        _redirect('https://origin.example:443/final', status: 303),
        ResponseBody.fromString('ok', 200),
      ]);
      final dio = Dio()..httpClientAdapter = RedirectAdapter(transport);
      final response = await dio.get<String>(
        start,
        queryParameters: {'extra': 'secret'},
        options: Options(
          headers: {
            'Cookie': 'secret',
            'Authorization': 'secret',
            'X-Custom': 'secret',
            'User-Agent': 'secret',
          },
          responseType: ResponseType.plain,
        ),
      );
      expect(response.data, 'ok');
      expect(response.realUri.path, '/final');
      expect(transport.requests, hasLength(5));
      expect(transport.requests[1].headers['X-Custom'], 'secret');
      expect(transport.requests[1].uri.query, isEmpty);
      expect(transport.requests[2].uri.query, 'download=1');
      for (final hop in transport.requests.skip(2)) {
        expect(hop.headers, isEmpty);
      }
    },
  );

  for (final location in [
    'http://origin.example/token',
    'ftp://cdn.example/data',
    'https://user@cdn.example/file',
    'https://[',
  ]) {
    test('invalid destination is never requested ($location)', () async {
      final transport = _Transport([_redirect(location)]);
      final dio = Dio()..httpClientAdapter = RedirectAdapter(transport);
      await expectLater(dio.get<String>(start), throwsA(isA<DioException>()));
      expect(transport.requests, hasLength(1));
    });
  }

  test('upgrading explicit HTTP cannot be followed by a downgrade', () async {
    final transport = _Transport([
      _redirect(start),
      _redirect('http://origin.example/again'),
    ]);
    final dio = Dio()..httpClientAdapter = RedirectAdapter(transport);
    await expectLater(
      dio.get<String>('http://origin.example'),
      throwsA(isA<DioException>()),
    );
    expect(transport.requests, hasLength(2));
  });

  test('cancelling during response release prevents the next hop', () async {
    final token = CancelToken();
    final body = StreamController<Uint8List>(onCancel: () => token.cancel());
    addTearDown(body.close);
    final transport = _Transport([
      _redirect('/next')..stream = body.stream,
      ResponseBody.fromString('unexpected', 200),
    ]);
    final adapter = RedirectAdapter(transport);
    final result = adapter.fetch(
      RequestOptions(path: start, cancelToken: token),
      null,
      null,
    );
    await expectLater(
      result,
      throwsA(
        isA<DioException>().having(
          (error) => error.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    expect(transport.requests, hasLength(1));
  });

  test('honors disabled redirects and a finite hop limit', () async {
    final transport = _Transport(List.generate(3, (_) => _redirect('/loop')));
    final dio = Dio()..httpClientAdapter = RedirectAdapter(transport);
    await expectLater(
      dio.get<String>(start, options: Options(followRedirects: false)),
      throwsA(isA<DioException>()),
    );
    expect(transport.requests, hasLength(1));
    await expectLater(
      dio.get<String>(start, options: Options(maxRedirects: 1)),
      throwsA(isA<DioException>()),
    );
    expect(transport.requests, hasLength(3));
  });

  test(
    'explicit local HTTP stays direct and callers never receive raw errors',
    () async {
      await AppLocalizations.load(const Locale('en'));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final paths = <String>[];
      server.listen((r) async {
        paths.add(r.uri.path);
        if (r.uri.path == '/first') {
          r.response.statusCode = 302;
          r.response.headers.set('location', '/data');
        } else if (r.uri.path == '/data') {
          r.response.write(r.headers.value('X-Test'));
        } else {
          r.response.statusCode = 403;
          r.response.write('private-marker');
        }
        await r.response.close();
      });
      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (s, {wrapWidth}) => logs.add(s ?? '');
      addTearDown(() => debugPrint = original);
      await HttpOverrides.runWithHttpOverrides(() async {
        final api = Request()..userAgent = 'test';
        final base = 'http://127.0.0.1:${server.port}';
        final response = await api.getFileResponseForUrlWithHeaders(
          '$base/first',
          {'X-Test': 'ok'},
        );
        expect(response.data, 'ok'.codeUnits);
        final url = '$base/private-marker?key=private-marker';
        for (final read in [
          api.getFileResponseForUrl,
          api.getTextResponseForUrl,
          api.getImage,
        ]) {
          await expectLater(
            read(url),
            throwsA(AppLocalizations.current.networkException),
          );
        }
        expect(paths, [
          '/first',
          '/data',
          '/private-marker',
          '/private-marker',
          '/private-marker',
        ]);
        expect(logs.join(), contains('status=403'));
        expect(logs.join(), isNot(contains('private-marker')));
      }, FlClashHttpOverrides());
    },
  );
}
