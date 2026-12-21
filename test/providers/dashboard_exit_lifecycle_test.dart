import 'dart:async';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

class _DelayedExit implements HttpClientAdapter {
  final sent = <Completer<ResponseBody>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final response = Completer<ResponseBody>();
    sent.add(response);
    return response.future;
  }

  void reply(int index, {int? address}) {
    sent[index].complete(
      ResponseBody.fromString(
        address == null
            ? '{}'
            : '{"ip":"192.0.2.$address","country":"SG","country_code":"SG","cc":"SG","org":"Example"}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late ProviderContainer container;
  late NetworkDetection detector;
  late _DelayedExit adapter;
  final events = <DiagnosticEvent>[];

  setUp(() {
    final original = request.dio.httpClientAdapter;
    request.dio.httpClientAdapter = adapter = _DelayedExit();
    events.clear();
    BetaDiagnostics.observerForTesting = (event, _) => events.add(event);
    container = ProviderContainer(
      overrides: [
        initProvider.overrideWithValue(true),
        runTimeProvider.overrideWithBuild((_, _) => 1),
      ],
    );
    detector = container.read(networkDetectionProvider.notifier);
    addTearDown(() {
      container.dispose();
      request.dio.httpClientAdapter = original;
      BetaDiagnostics.observerForTesting = null;
    });
  });

  testWidgets(
    'leaving cancels queued exit checks even when back before dispatch',
    (tester) async {
      detector.onDashboardVisible(0);
      final page = container.read(currentPageLabelProvider.notifier);
      page.toPage(PageLabel.proxies);
      page.toPage(PageLabel.dashboard);
      await tester.pump(commonDuration);
      expect(adapter.sent, isEmpty);
      detector.onDashboardVisible(0);
      await tester.pump(commonDuration);
      expect(adapter.sent, hasLength(6));
      page.toPage(PageLabel.profiles);
      await tester.pump();
      expect(events, [DiagnosticEvent.ipCancelled]);
      expect(container.read(networkDetectionProvider).isLoading, isFalse);
      await tester.pump(const Duration(seconds: 20));
      expect(adapter.sent, hasLength(6));
    },
  );

  testWidgets('stale path cannot publish during debounce of the next request', (
    tester,
  ) async {
    detector.onDashboardVisible(0);
    await tester.pump(commonDuration);
    container.read(checkIpNumProvider.notifier).add();
    detector.onDashboardVisible(1);
    adapter.reply(5, address: 7);
    await tester.pump(const Duration(milliseconds: 10));
    expect(container.read(networkDetectionProvider).ipInfo, isNull);
    await tester.pump(commonDuration);
    expect(adapter.sent, hasLength(12));
    adapter.reply(11, address: 8);
    await tester.pump(const Duration(milliseconds: 10));
    expect(container.read(networkDetectionProvider).ipInfo?.ip, '192.0.2.8');
    detector.onDashboardVisible(1);
    await tester.pump(const Duration(seconds: 15));
    expect(adapter.sent, hasLength(12));
    expect(events, [DiagnosticEvent.ipCancelled, DiagnosticEvent.ipSuccess]);
  });

  testWidgets(
    'known offline skips dispatch and reconnect starts just one fresh round',
    (tester) async {
      final network = container.read(connectivityResultsProvider.notifier);
      network.set([ConnectivityResult.none]);
      detector.onDashboardVisible(0);
      await tester.pump(commonDuration);
      expect(adapter.sent, isEmpty);
      expect(container.read(networkDetectionProvider).isLoading, isFalse);
      network.set([ConnectivityResult.mobile]);
      container.read(checkIpNumProvider.notifier).add();
      detector.onDashboardVisible(1);
      detector.onDashboardVisible(1);
      await tester.pump(commonDuration);
      expect(adapter.sent, hasLength(6));
      adapter.reply(5, address: 8);
      await tester.pump(const Duration(milliseconds: 10));
      expect(
        container.read(networkDetectionProvider).ipInfo?.organization,
        'Example',
      );
      network.set([ConnectivityResult.none]);
      await tester.pump();
      expect(container.read(networkDetectionProvider).ipInfo, isNull);
      await tester.pump(const Duration(seconds: 15));
      expect(events, [DiagnosticEvent.ipSuccess]);
    },
  );

  testWidgets(
    'all fail, manual retry and foreground recovery use separate rounds',
    (tester) async {
      detector.onDashboardVisible(0);
      await tester.pump(commonDuration);
      for (var i = 0; i < 6; i++) {
        adapter.reply(i);
      }
      await tester.pump(const Duration(seconds: 3));
      expect(events.last, DiagnosticEvent.ipFailed);
      expect(container.read(networkDetectionProvider).hasChecked, isTrue);
      expect(container.read(networkDetectionProvider).isLoading, isFalse);
      detector.startCheck(force: true);
      await tester.pump(commonDuration);
      final foreground = container.read(appForegroundProvider.notifier);
      foreground.set(false);
      await tester.pump();
      expect(events.last, DiagnosticEvent.ipCancelled);
      foreground.set(true);
      detector.onDashboardVisible(0);
      await tester.pump(commonDuration);
      adapter.reply(17, address: 9);
      adapter.reply(11, address: 8);
      await tester.pump(const Duration(seconds: 15));
      expect(container.read(networkDetectionProvider).ipInfo?.ip, '192.0.2.9');
      expect(events.last, DiagnosticEvent.ipSuccess);
    },
  );
}
