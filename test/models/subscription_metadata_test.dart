import 'dart:typed_data';

import 'package:dio/dio.dart' show Headers;
import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const original = Profile(
    id: 7,
    label: 'original',
    url: 'https://a.example/sub',
    autoUpdateDuration: Duration(hours: 1),
    subscriptionInfo: SubscriptionInfo(total: 42),
    order: 3,
  );

  test('missing or malformed metadata is unknown, unlike explicit zero', () {
    for (final values in <List<String>?>[
      null,
      [],
      [''],
      [';;; ; ;'],
      ['junk; upload=; expire=-1; TOTAL=NaN; download=3.5; other=1'],
      ['upload=0x2; total=+1; total=1=2; =5'],
      ['total=9223372036854775808; expire=8640000000001'],
      ['upload=9223372036854775807; download=1'],
    ]) {
      expect(SubscriptionInfo.fromHeaderValues(values), isNull);
    }
    expect(
      SubscriptionInfo.fromHeaderValues(['total=0']),
      const SubscriptionInfo(),
    );
    expect(
      SubscriptionInfo.formHString('extra; upload=1; total=42;'),
      const SubscriptionInfo(upload: 1, total: 42),
    );
    expect(SubscriptionInfo.formHString(null), const SubscriptionInfo());
  });

  test(
    'repeated fields select the last valid value and ignore bad fragments',
    () {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final response = ProfileSourceResponse.fromDownload(
        bytes: bytes,
        headers: Headers.fromMap({
          'Subscription-Userinfo': [
            ' ; upload = 7; TOTAL=42; extra; download=3; total=-1;',
            'total=11, download = 0; upload=7=9; expire=1700000000;',
            'total=oops; expire=8640000000001',
          ],
          'Content-Disposition': [
            'attachment; filename="first.yaml"',
            'attachment; filename="second.yaml"',
          ],
        }),
      );
      expect(response.bytes, same(bytes));
      expect(
        response.subscriptionInfo,
        const SubscriptionInfo(upload: 7, total: 11, expire: 1700000000),
      );
      expect(response.fallbackLabel, 'first.yaml');
    },
  );

  test(
    'malformed filename and empty traffic headers do not block the body',
    () {
      final bytes = Uint8List.fromList([4, 5]);
      final response = ProfileSourceResponse.fromDownload(
        bytes: bytes,
        headers: Headers.fromMap({
          'content-disposition': ["attachment; filename*=UTF-8''%ZZ"],
          'subscription-userinfo': ['invalid', ''],
        }),
      );
      expect(response.bytes, same(bytes));
      expect(response.fallbackLabel, isNull);
      expect(response.subscriptionInfo, isNull);
      final merged = mergeRemoteProfileResponse(
        original,
        response,
        updatedAt: DateTime.utc(2026),
      );
      expect(merged.subscriptionInfo, isNull);
      expect(merged.label, original.label);
    },
  );

  test(
    'editing the URL clears copied quota before download, including in Drift',
    () async {
      final db = Database(NativeDatabase.memory());
      addTearDown(db.close);
      final incoming = original.copyWith(
        url: 'https://b.example/sub',
        order: 4,
      );
      final edited = prepareProfileForPut(original, incoming);
      expect(edited.url, incoming.url);
      expect(edited.order, original.order);
      expect(edited.subscriptionInfo, isNull);
      await db.profiles.put(original.toCompanion());
      expect(
        (await db.profilesDao.query().get()).single.subscriptionInfo,
        original.subscriptionInfo,
      );
      await db.profiles.put(edited.toCompanion());
      expect(
        (await db.profilesDao.query().get()).single.subscriptionInfo,
        isNull,
      );
      final refreshed = mergeRemoteProfileResponse(
        edited,
        ProfileSourceResponse.fromDownload(
          bytes: Uint8List(0),
          headers: Headers.fromMap({
            'subscription-userinfo': ['total=0'],
          }),
        ),
        updatedAt: DateTime.utc(2026),
      );
      await db.profiles.put(
        prepareProfileForPut(edited, refreshed).toCompanion(),
      );
      expect(
        (await db.profilesDao.query().get()).single.subscriptionInfo,
        const SubscriptionInfo(),
      );
      expect(prepareProfileForPut(null, original), same(original));
    },
  );
}
