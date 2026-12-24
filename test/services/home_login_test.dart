import 'package:fl_clash/services/home_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const link = 'https://login.tailscale.com/a/test-only';
  test(
    'one official browser handoff, no stale or unsolicited redirects',
    () async {
      var active = true;
      final opened = <Uri>[];
      Future<bool> browser(Uri uri) async {
        opened.add(uri);
        return true;
      }

      final ops = <String>[];
      await openHomeLogin(
        () => active,
        (op) async {
          ops.add(op);
          return op == 'renew' ? link : 'login';
        },
        browser,
        delay: Duration.zero,
      );
      expect(opened, [Uri.parse(link)]);
      expect(ops.where((e) => e == 'renew'), hasLength(1));
      for (final result in ['connected', 'approval']) {
        await openHomeLogin(() => active, (_) async => result, browser);
      }
      await openHomeLogin(() => active, (_) async {
        active = false;
        return link;
      }, browser);
      expect(opened, hasLength(1));
    },
  );
  test(
    'transient IPC loss retries and missing sign-in link times out',
    () async {
      var count = 0;
      await openHomeLogin(
        () => true,
        (_) async => ++count == 1 ? 'unavailable' : link,
        (_) async => true,
        delay: Duration.zero,
      );
      expect(count, 2);
      await expectLater(
        openHomeLogin(
          () => true,
          (_) async => 'connecting',
          (_) async => fail('missing link'),
          delay: Duration.zero,
        ),
        throwsA(
          isA<HomeNetworkException>().having((e) => e.code, 'code', 'timeout'),
        ),
      );
    },
  );
  test('foreign and malformed login targets never reach the browser', () async {
    for (final bad in [
      'http://login.tailscale.com/a/token',
      'https://login.tailscale.com.evil.example/a/token',
      'https://login.tailscale.com@evil.example/a/token',
      'https://login.tailscale.com/admin',
      'https://login.tailscale.com/a/token?next=x',
      'https://login.tailscale.com/a/../other',
      'https://login.tailscale.com/a/token\n',
      'intent://x',
      'inactive',
    ]) {
      await expectLater(
        openHomeLogin(
          () => true,
          (_) async => bad,
          (_) async => fail('untrusted handoff'),
        ),
        throwsA(isA<HomeNetworkException>()),
      );
    }
  });
  test('browser platform errors stay private', () async {
    await expectLater(
      openHomeLogin(
        () => true,
        (_) async => link,
        (_) async => throw Exception(link),
      ),
      throwsA(
        isA<HomeNetworkException>().having((e) => e.code, 'code', 'browser'),
      ),
    );
  });
}
