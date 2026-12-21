import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/views/config/runtime_field_spec.dart';
import 'package:flutter_test/flutter_test.dart';

RuntimeProtocolDraft _draft(String type, Document values, bool inline) {
  final row = {
    'name': 'sample',
    'type': type,
    'port': 443,
    'server': 'example.invalid',
    ...values,
  };
  if (inline) {
    return RuntimeProtocolDraft(
      {
        'proxy-providers': {
          'p': {
            'type': 'inline',
            'payload': [row],
          },
        },
      },
      ['proxy-providers', 'p', 'payload', '0'],
    );
  }
  return RuntimeProtocolDraft(
    {
      'proxies': [row],
    },
    ['proxies', '0'],
  );
}

String _hint(RuntimeProtocolDraft d) => d.accountGroup((zh, en) => en)!.hint;

void main() {
  for (final inline in [false, true]) {
    group(inline ? 'inline' : 'standalone', () {
      RuntimeProtocolDraft draft(String type, Document values) =>
          _draft(type, values, inline);
      test(
        'SSH honors decoded login spelling without adding another username',
        () {
          final d = draft('ssh', {
            'Username': 'sample',
            'host_key': <String>[],
          });
          expect(d.validate(), isNull);
          expect(d.requiredFields, contains('Username'));
          expect(
            runtimeSuggestedFields(d.root, d.path),
            isNot(contains('username')),
          );
          expect(_hint(d), contains('unchecked'));
          expect(d.available('private-key-passphrase'), isFalse);
          d.row['private_key'] = 'key';
          expect(d.available('private-key-passphrase'), isTrue);
          d.row['host_key'] = ['trusted'];
          expect(_hint(d), isNot(contains('unchecked')));
          expect(d.row.containsKey('username'), isFalse);
        },
      );
      test(
        'multiple aliases stop with a fixed key while canonical spelling wins',
        () {
          for (final type in [
            'http',
            'socks5',
            'gost-relay',
            'trusttunnel',
            'ssh',
          ]) {
            final d = draft(type, {'USERNAME': 'ONE', 'Username': 'TWO'});
            expect(d.ambiguousAuth, isTrue);
            expect(d.validate()?.field, 'username');
            expect(_hint(d), 'Ambiguous authentication settings.');
            d.row['username'] = 'chosen';
            expect(d.ambiguousAuth, isFalse);
            expect(d.validate(), isNull);
          }
        },
      );
      test('HTTP warns only on credentials sent including custom spelling', () {
        final d = draft('http', {'username': 'ONE'});
        expect(_hint(d), isNot(contains('plaintext')));
        d.row['Headers'] = {'proxy-authorization': 'TWO'};
        expect(_hint(d), contains('plaintext'));
        d.row['Password'] = 'THREE';
        expect(_hint(d), contains('duplicate'));
        expect(_hint(d), isNot(matches('ONE|TWO|THREE')));
        d.row['TLS'] = true;
        expect(_hint(d), isNot(contains('plaintext')));
      });
      test(
        'SOCKS5 and Relay have different password-only behavior and byte limits',
        () {
          for (final type in ['socks5', 'gost-relay']) {
            final d = draft(type, {'password': '界' * 86});
            expect(d.validate()?.field, type == 'socks5' ? null : 'password');
            expect(_hint(d).contains('plaintext'), type == 'gost-relay');
            d.row['username'] = 'user';
            expect(d.validate()?.field, 'password');
            d.row['password'] = '界' * 85;
            expect(d.validate(), isNull);
            d.row['username'] = 'a' * 256;
            expect(d.validate()?.field, 'username');
          }
        },
      );
      test('only active client TLS needs both parts, dormant keys survive', () {
        for (final type in ['http', 'socks5', 'gost-relay', 'trusttunnel']) {
          final d = draft(type, {'private_key': 'secret'});
          if (type != 'trusttunnel') {
            expect(d.available('certificate'), isFalse);
            expect(d.validate(), isNull);
            d.row['tls'] = true;
          }
          expect(d.available('certificate'), isTrue);
          expect(d.validate()?.field, 'certificate / private-key');
          d.row['certificate'] = 'cert';
          expect(d.validate(), isNull);
          expect(d.row['private_key'], 'secret');
          d.row['skip_cert_verify'] = true;
          expect(_hint(d), contains('skipped'));
        }
      });
      test(
        'TrustTunnel accepts implicit ALPN and requires the active protocol for explicit lists',
        () {
          final d = draft('trusttunnel', {});
          for (final quic in [false, true]) {
            d.row['QUIC'] = quic;
            expect(d.available('cwnd'), quic);
            expect(d.available('client-fingerprint'), !quic);
            for (final list in [
              <String>[],
              ['h2', 'h3'],
              [quic ? 'h3' : 'h2'],
            ]) {
              d.row['alpn'] = list;
              expect(d.validate(), isNull);
            }
            d.row['alpn'] = [quic ? 'h2' : 'h3'];
            expect(d.validate()?.field, 'alpn');
          }
        },
      );
    });
  }
}
