import 'dart:io';
import 'dart:ui' show Locale;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

const _prefix =
    'proxies:\n  - {name: A, type: http, server: 127.0.0.1, port: 8080}\n';
const _complete = '${_prefix}rules:\n  - MATCH,A\n';

class _Profiles extends Profiles {
  _Profiles(this.profile);

  final Profile profile;

  @override
  List<Profile> build() => [profile];
}

void main() {
  late HttpServer server;
  late String base;
  late Profile profile;
  final paths = <String>[];
  final ranges = <String?>[];

  setUpAll(() async {
    await AppLocalizations.load(const Locale('en'));
    final home = await Directory.systemTemp.createTemp('subscription-source-');
    AppPath.useDirectoryForTesting(home);
    addTearDown(() async {
      AppPath.resetForTesting();
      await home.delete(recursive: true);
    });
    final agent = request.userAgent;
    request.userAgent = 'loopback';
    addTearDown(() => request.userAgent = agent);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    base = 'http://127.0.0.1:${server.port}';
    profile = Profile(
      id: 7,
      url: '$base/complete',
      autoUpdateDuration: const Duration(days: 1),
      subscriptionInfo: const SubscriptionInfo(total: 999),
    );
    server.listen((r) async {
      final path = r.uri.path;
      paths.add(path);
      ranges.add(r.headers.value(HttpHeaders.rangeHeader));
      final response = r.response;
      if (path == '/truncated') {
        final socket = await response.detachSocket(writeHeaders: false);
        socket.write(
          'HTTP/1.1 200 OK\r\n'
          'Content-Length: ${_complete.length}\r\n'
          'Connection: close\r\n\r\n$_prefix',
        );
        await socket.close();
        return;
      }
      response.headers.set('subscription-userinfo', 'bad=xyz; total=123');
      switch (path) {
        case '/redirect':
          response.statusCode = 302;
          response.headers.set('location', '/partial');
        case '/empty':
          response.statusCode = 204;
        case '/accepted':
          response.statusCode = 202;
          response.write(_complete);
        case '/partial':
        case '/ranged':
        case '/bare':
          response.statusCode = path == '/ranged' ? 200 : 206;
          if (path != '/bare') {
            response.headers.set(
              'Content-Range',
              'bytes 0-${_prefix.length - 1}/${_complete.length}',
            );
          }
          response.write(_prefix);
        default:
          response.write(_complete);
      }
      await response.close();
    });
  });

  setUp(() {
    paths.clear();
    ranges.clear();
  });

  test(
    'complete subscription accepts valid counters beside malformed ones',
    () async {
      final result = await profile.downloadSource();
      expect(result.bytes, _complete.codeUnits);
      expect(result.subscriptionInfo?.total, 123);
      expect(ranges, [null]);
    },
  );

  test('ordinary file downloads retain their own response semantics', () async {
    final result = await request.getFileResponseForUrl('$base/partial');
    expect(result.statusCode, 206);
    expect(result.data, _prefix.codeUnits);
  });

  for (final endpoint in [
    'partial',
    'bare',
    'ranged',
    'empty',
    'accepted',
    'redirect',
    'truncated',
  ]) {
    test('rejects $endpoint before replacing the source or quota', () async {
      final target = await profile.file;
      await target.parent.create(recursive: true);
      await target.writeAsString(_complete);
      final container = ProviderContainer(
        overrides: [profilesProvider.overrideWith(() => _Profiles(profile))],
      );
      addTearDown(container.dispose);
      final edited = profile.copyWith(url: '$base/$endpoint?token=private');
      await expectLater(
        container
            .read(profilesActionProvider.notifier)
            .updateProfile(edited, publishInput: true),
        throwsA(AppLocalizations.current.networkException),
      );
      expect(paths, ['/$endpoint', if (endpoint == 'redirect') '/partial']);
      expect(ranges, everyElement(isNull));
      expect(container.read(profilesProvider).single, profile);
      expect(await target.readAsString(), _complete);
      expect(await target.parent.list().length, 1);
    });
  }
}
