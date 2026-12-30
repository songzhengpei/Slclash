import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/fixed.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
  });

  tearDown(() {
    container.dispose();
  });

  group('DelayDataSource', () {
    test('clear removes same URL and proxy cache from prior lifetime', () {
      final notifier = container.read(delayDataSourceProvider.notifier);
      notifier.setDelay(
        const Delay(url: 'https://example.com', name: 'same', value: 80),
      );

      notifier.clear();

      expect(container.read(delayDataSourceProvider), isEmpty);
    });

    test('setDelay copies inner map instead of mutating previous state', () {
      const url = 'https://example.com';
      final notifier = container.read(delayDataSourceProvider.notifier);
      notifier.setDelay(const Delay(url: url, name: 'node-a', value: 40));

      final previousInner = container.read(delayDataSourceProvider)[url]!;
      notifier.setDelay(const Delay(url: url, name: 'node-b', value: 90));
      final nextInner = container.read(delayDataSourceProvider)[url]!;

      expect(identical(previousInner, nextInner), isFalse);
      expect(previousInner, {'node-a': 40});
      expect(nextInner, {'node-a': 40, 'node-b': 90});
    });
  });

  group('Providers', () {
    test('setProvider matches both name and type without overwriting sibling type', () {
      final proxyProvider = ExternalProvider(
        name: 'shared',
        type: 'Proxy',
        count: 10,
        vehicleType: 'HTTP',
        updateAt: DateTime.utc(2026, 1, 1),
      );
      final ruleProvider = ExternalProvider(
        name: 'shared',
        type: 'Rule',
        count: 50,
        vehicleType: 'HTTP',
        updateAt: DateTime.utc(2026, 1, 1),
      );
      final notifier = container.read(providersProvider.notifier);
      notifier.value = [proxyProvider, ruleProvider];

      notifier.setProvider(ruleProvider.copyWith(count: 60));
      expect(container.read(providersProvider)[0], proxyProvider);
      expect(container.read(providersProvider)[1].count, 60);

      notifier.setProvider(proxyProvider.copyWith(count: 15));
      expect(container.read(providersProvider)[0].count, 15);
      expect(container.read(providersProvider)[1].count, 60);
    });
  });

  group('Loading provider', () {
    testWidgets('refcounts overlapping start/stop calls and clears after min duration', (tester) async {
      final localContainer = ProviderContainer();
      addTearDown(localContainer.dispose);
      final notifier = localContainer.read(
        loadingProvider(LoadingTag.proxies).notifier,
      );

      notifier.start();
      notifier.start();
      expect(localContainer.read(loadingProvider(LoadingTag.proxies)), isTrue);

      await notifier.stop();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(localContainer.read(loadingProvider(LoadingTag.proxies)), isTrue);

      await notifier.stop();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(localContainer.read(loadingProvider(LoadingTag.proxies)), isFalse);
    });

    testWidgets('cancels pending stop timer on dispose', (tester) async {
      final localContainer = ProviderContainer();
      final notifier = localContainer.read(
        loadingProvider(LoadingTag.proxies).notifier,
      );

      notifier.start();
      await notifier.stop();
      localContainer.dispose();
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('RealTunEnable provider', () {
    test('default is false', () {
      expect(container.read(realTunEnableProvider), false);
    });

    test('can update to true', () {
      container.read(realTunEnableProvider.notifier).update((_) => true);
      expect(container.read(realTunEnableProvider), true);
    });
  });

  group('Logs provider', () {
    test('batches log writes', () async {
      final notifier = container.read(logsProvider.notifier);
      notifier.value = FixedList(500);

      notifier.add(Log.app('first'));
      notifier.add(Log.app('second'));

      expect(container.read(logsProvider).list, isEmpty);

      await Future.delayed(const Duration(milliseconds: 1100));

      final logs = container.read(logsProvider).list;
      expect(logs.map((log) => log.payload), ['first', 'second']);
    });
  });

  group('Packages provider', () {
    test('default is empty list', () {
      expect(container.read(packagesProvider), isEmpty);
    });

    test('can update state', () {
      const pkg = Package(
        packageName: 'test.app',
        label: 'Test App',
        system: false,
        internet: true,
        lastUpdateTime: 0,
      );
      container.read(packagesProvider.notifier).update((_) => [pkg]);
      expect(container.read(packagesProvider).length, 1);
      expect(container.read(packagesProvider).first.packageName, 'test.app');
    });
  });

  group('SystemBrightness provider', () {
    test('default is dark', () {
      expect(container.read(systemBrightnessProvider), Brightness.dark);
    });

    test('can update to light', () {
      container
          .read(systemBrightnessProvider.notifier)
          .update((_) => Brightness.light);
      expect(container.read(systemBrightnessProvider), Brightness.light);
    });
  });

  group('LocalIp provider', () {
    test('default is null', () {
      expect(container.read(localIpProvider), null);
    });

    test('can set IP', () {
      container.read(localIpProvider.notifier).update((_) => '192.168.1.1');
      expect(container.read(localIpProvider), '192.168.1.1');
    });
  });

  group('RunTime provider', () {
    test('default is null', () {
      expect(container.read(runTimeProvider), null);
    });

    test('can set runtime', () {
      container.read(runTimeProvider.notifier).update((_) => 3600);
      expect(container.read(runTimeProvider), 3600);
    });
  });

  group('ViewSize provider', () {
    test('default is zero', () {
      expect(container.read(viewSizeProvider), Size.zero);
    });

    test('can update size', () {
      container
          .read(viewSizeProvider.notifier)
          .update((_) => const Size(800, 600));
      final value = container.read(viewSizeProvider);
      expect(value.width, 800);
      expect(value.height, 600);
    });
  });

  group('SideWidth provider', () {
    test('default is 0', () {
      expect(container.read(sideWidthProvider), 0.0);
    });

    test('can update side width', () {
      container.read(sideWidthProvider.notifier).update((_) => 300.0);
      expect(container.read(sideWidthProvider), 300.0);
    });
  });

  group('viewWidth provider (derived)', () {
    test('derives from viewSize width', () {
      container
          .read(viewSizeProvider.notifier)
          .update((_) => const Size(800, 600));
      expect(container.read(viewWidthProvider), 800);
    });
  });

  group('Init provider', () {
    test('default is false', () {
      expect(container.read(initProvider), false);
    });

    test('can update to true', () {
      container.read(initProvider.notifier).update((_) => true);
      expect(container.read(initProvider), true);
    });
  });

  group('CurrentPageLabel provider', () {
    test('default is dashboard', () {
      expect(container.read(currentPageLabelProvider), PageLabel.dashboard);
    });

    test('toPage changes page', () {
      container
          .read(currentPageLabelProvider.notifier)
          .toPage(PageLabel.proxies);
      expect(container.read(currentPageLabelProvider), PageLabel.proxies);
    });

    test('toProfiles changes page', () {
      container.read(currentPageLabelProvider.notifier).toProfiles();
      expect(container.read(currentPageLabelProvider), PageLabel.profiles);
    });
  });

  group('SortNum provider', () {
    test('default is 0', () {
      expect(container.read(sortNumProvider), 0);
    });

    test('can update', () {
      container.read(sortNumProvider.notifier).update((_) => 5);
      expect(container.read(sortNumProvider), 5);
    });
  });

  group('BackBlock provider', () {
    test('default is false', () {
      expect(container.read(backBlockProvider), false);
    });

    test('can update', () {
      container.read(backBlockProvider.notifier).update((_) => true);
      expect(container.read(backBlockProvider), true);
    });
  });

  group('Version provider', () {
    test('default is 0', () {
      expect(container.read(versionProvider), 0);
    });

    test('can set version', () {
      container.read(versionProvider.notifier).update((_) => 3);
      expect(container.read(versionProvider), 3);
    });
  });

  group('Groups provider', () {
    test('default is empty', () {
      expect(container.read(groupsProvider), isEmpty);
    });

    test('can set groups', () {
      final groups = [
        const Group(name: 'G1', type: GroupType.Selector, now: 'auto'),
      ];
      container.read(groupsProvider.notifier).update((_) => groups);
      expect(container.read(groupsProvider).length, 1);
      expect(container.read(groupsProvider).first.name, 'G1');
    });
  });

  group('TotalTraffic provider', () {
    test('default is empty Traffic', () {
      final t = container.read(totalTrafficProvider);
      expect(t.up, 0);
      expect(t.down, 0);
    });
  });

  group('CheckIpNum provider', () {
    test('default is 0', () {
      expect(container.read(checkIpNumProvider), 0);
    });

    test('increment works', () {
      container.read(checkIpNumProvider.notifier).update((_) => 3);
      expect(container.read(checkIpNumProvider), 3);
    });
  });

  group('CoreStatus provider', () {
    test('default is disconnected', () {
      expect(container.read(coreStatusProvider), CoreStatus.disconnected);
    });
  });

  group('Query provider', () {
    test('debounces non-empty proxy search query', () async {
      final subscription = container.listen(
        queryProvider(QueryTag.proxies),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final notifier = container.read(queryProvider(QueryTag.proxies).notifier);

      notifier.value = 'h';
      notifier.value = 'hk';

      expect(container.read(queryProvider(QueryTag.proxies)), '');

      await Future.delayed(const Duration(milliseconds: 240));

      expect(container.read(queryProvider(QueryTag.proxies)), 'hk');
    });

    test('clears proxy search query immediately', () async {
      final subscription = container.listen(
        queryProvider(QueryTag.proxies),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final notifier = container.read(queryProvider(QueryTag.proxies).notifier);

      notifier.value = 'hk';
      await Future.delayed(const Duration(milliseconds: 240));
      notifier.value = '';

      expect(container.read(queryProvider(QueryTag.proxies)), '');
    });

    test('keeps non-proxy query updates synchronous', () {
      final subscription = container.listen(
        queryProvider(QueryTag.access),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final notifier = container.read(queryProvider(QueryTag.access).notifier);

      notifier.value = 'browser';

      expect(container.read(queryProvider(QueryTag.access)), 'browser');
    });
  });

  group('NetworkDetection provider', () {
    late HttpClientAdapter originalAdapter;

    setUp(() {
      originalAdapter = request.dio.httpClientAdapter;
    });

    tearDown(() {
      request.dio.httpClientAdapter = originalAdapter;
    });

    testWidgets(
      'ignores a canceled stale check after a newer check succeeds',
      (tester) async {
        request.dio.httpClientAdapter = _DelayedCancelIpAdapter();
        final container = ProviderContainer(
          overrides: [
            initProvider.overrideWithBuild((_, _) => true),
            runTimeProvider.overrideWithBuild((_, _) => 1),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(networkDetectionProvider.notifier);
        notifier.startCheck();
        await tester.pump(commonDuration + const Duration(milliseconds: 50));

        notifier.startCheck();
        // Allow the same-IP metadata window to close before the old
        // adapter reports cancellation at 500 ms.
        await tester.pump(
          commonDuration + const Duration(milliseconds: 250),
        );

        expect(container.read(networkDetectionProvider).ipInfo?.ip, '2.2.2.2');
        expect(container.read(networkDetectionProvider).isLoading, false);

        await tester.pump(const Duration(milliseconds: 620));

        expect(container.read(networkDetectionProvider).ipInfo?.ip, '2.2.2.2');
        expect(container.read(networkDetectionProvider).isLoading, false);
      },
    );
  });
}

class _DelayedCancelIpAdapter implements HttpClientAdapter {
  CancelToken? _firstBatch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    _firstBatch ??= options.cancelToken!;
    if (identical(options.cancelToken, _firstBatch)) {
      final completer = Completer<ResponseBody>();
      cancelFuture?.then((_) {
        Timer(const Duration(milliseconds: 500), () {
          if (completer.isCompleted) return;
          completer.completeError(
            DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
              error: 'cancelled',
            ),
          );
        });
      });
      return completer.future;
    }

    return Future.delayed(
      const Duration(milliseconds: 10),
      () => ResponseBody.fromString(
        '{"ip":"2.2.2.2","country_code":"US"}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
  }

  @override
  void close({bool force = false}) {}
}
