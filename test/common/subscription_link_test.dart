import 'dart:typed_data';
import 'package:dio/dio.dart' show Headers;
import 'package:fl_clash/common/subscription_link.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const url = 'https://vault.example/config/main/key?x=a%2Bb&y=+v%3D#anchor';
  const name = '主配置 + A&B #1';
  final query =
      'url=${Uri.encodeComponent(url)}&name=${Uri.encodeComponent(name)}';

  test('preserves the exact signed URL and decodes the name once', () {
    for (final scheme in ['clash', 'clashmeta', 'flclash']) {
      final link = SubscriptionLink.parse('$scheme://install-config?$query')!;
      expect(link.name, name);
      expect(link.url, url);
    }
    expect(SubscriptionLink.parse('  $url  ')!.url, url);
    expect(
      SubscriptionLink.parse(
        'clash://install-config?url=https%3A%2F%2Fexample.org%2Fs',
      )!.name,
      isNull,
    );
  });

  test('ignores invalid, ambiguous or nested install links', () {
    for (final bad in [
      null,
      '',
      'other',
      'ftp://x.example/a',
      'https://',
      'https://host:99999',
      'clash://other?$query',
      'clash://install-config/?name=x',
      'clash://install-config?url=file:///data',
      'clash://install-config?url=clash://install-config?$query',
      'clash://install-config?$query&url=https://other.example',
      'clash://install-config?url=https://example.org/%0Afoo',
      'clash://install-config?$query&bad=%FF',
    ]) {
      expect(SubscriptionLink.parse(bad), isNull, reason: bad);
    }
  });

  test('plain QR uses the vault name, explicit QR name wins over headers', () {
    final headers = Headers.fromMap({
      'content-disposition': [
        "inline; filename*=UTF-8''%E4%B8%BB%E9%85%8D%E7%BD%AE",
      ],
    });
    final response = ProfileSourceResponse.fromDownload(
      bytes: Uint8List(1),
      headers: headers,
    );
    for (final raw in [url, 'clash://install-config?$query']) {
      final link = SubscriptionLink.parse(raw)!;
      final merged = mergeRemoteProfileResponse(
        Profile(
          id: 7,
          label: link.name ?? '',
          url: link.url,
          autoUpdateDuration: const Duration(hours: 1),
        ),
        response,
        updatedAt: DateTime.utc(2026),
      );
      expect(merged.label, raw == url ? '主配置' : name);
      expect(merged.url, url);
    }
  });
}
