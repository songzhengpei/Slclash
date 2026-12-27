import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Batch 9 baseline — Go wrapper & 11 Mihomo patches contract', () {
    test('all 11 Mihomo patches in mihomo_patcher.dart exist on disk and are documented in README', () async {
      final patcher = await File(
        'plugins/setup/buildkit/build_tool/lib/src/mihomo_patcher.dart',
      ).readAsString();
      final readme = await File(
        'core/patches/mihomo/README.md',
      ).readAsString();

      final patchNames = RegExp(r"'([a-z0-9-]+\.patch)'")
          .allMatches(patcher)
          .map((m) => m.group(1)!)
          .toList();

      expect(patchNames, hasLength(11));
      for (final name in patchNames) {
        final file = File('core/patches/mihomo/$name');
        expect(await file.exists(), isTrue, reason: 'Missing patch file: $name');
        expect(await file.length(), greaterThan(0));
        expect(readme, contains(name));
      }
    });

    test('core/action.go has top-level recover and core/lib.go protects eventListener with mutex', () async {
      final actionGo = await File('core/action.go').readAsString();
      final libGo = await File('core/lib.go').readAsString();
      final cpp = await File('android/core/src/main/cpp/core.cpp').readAsString();

      expect(actionGo, contains('if r := recover(); r != nil'));
      expect(libGo, contains('eventListenerLock sync.Mutex'));
      // Verify C++ JNI frees C.CString returned by traffic getters.
      expect(cpp, contains('free_string(traffic)'));
    });

    test('dns-network-handover.patch invalidates resolver cache on network generation change', () async {
      final patch = await File(
        'core/patches/mihomo/dns-network-handover.patch',
      ).readAsString();
      final handoverGo = await File('core/dns_handover.go').readAsString();

      expect(handoverGo, contains('dialer.AdvanceNetworkGeneration()'));
      expect(patch, contains('r.cacheNetwork != network'));
      expect(patch, contains('r.invalidateLocked()'));
    });
  });

  group('Batch 9 regression guards (STAB-043 ~ STAB-046)', () {
    test('STAB-043: handleChangeProxy, quickSetup, updateConfigLocked, handleGetCountryCode, and handleAsyncTestDelay guard panics, nils, and type assertions', () async {
      final hubGo = await File('core/hub.go').readAsString();
      final libGo = await File('core/lib.go').readAsString();
      final commonGo = await File('core/common.go').readAsString();

      // Part A: handleChangeProxy recovers panics, checks nil GroupName/ProxyName,
      // and safely ok-checks group.(*adapter.Proxy).
      final cpStart = hubGo.indexOf('func handleChangeProxy(');
      final cpEnd = hubGo.indexOf('func handleGetTraffic(', cpStart);
      final cpBlock = hubGo.substring(cpStart, cpEnd);
      expect(cpBlock, contains('go func()'));
      expect(cpBlock, contains('recover()'));
      expect(cpBlock, contains('params.GroupName == nil'));
      expect(cpBlock, contains('params.ProxyName == nil'));
      expect(cpBlock, contains('adapterProxy, ok := group.(*adapter.Proxy)'));

      // Part B: quickSetup CGO export recovers panics before returning/releasing.
      final qsStart = libGo.indexOf('func quickSetup(');
      final qsEnd = libGo.indexOf('//export setEventListener', qsStart);
      final qsBlock = libGo.substring(qsStart, qsEnd);
      expect(qsBlock, contains('go func()'));
      expect(qsBlock, contains('recover()'));

      // Part C: updateConfigLocked guards nil currentConfig / General and Tun pointer fields.
      final ucStart = commonGo.indexOf('func updateConfigLocked(');
      final ucEnd = commonGo.indexOf('if params.AllowLan != nil', ucStart);
      final ucHeader = commonGo.substring(ucStart, ucEnd);
      expect(ucHeader, contains('currentConfig == nil || currentConfig.General == nil'));

      // Part D: handleGetCountryCode recovers panics and guards net.ParseIP(ip) == nil.
      final ccStart = hubGo.indexOf('func handleGetCountryCode(');
      final ccEnd = hubGo.indexOf('func handleGetMemory(', ccStart);
      final ccBlock = hubGo.substring(ccStart, ccEnd);
      expect(ccBlock, contains('go func()'));
      expect(ccBlock, contains('recover()'));
      expect(ccBlock, contains('parsedIP := net.ParseIP(ip)'));
      expect(ccBlock, contains('parsedIP == nil'));
    });

    test('STAB-044: handleStartLog and handleStopLog protect global logSubscriber with logSubscriberLock', () async {
      final hubGo = await File('core/hub.go').readAsString();

      expect(hubGo, contains('logSubscriberLock'));
      final startLog = hubGo.indexOf('func handleStartLog()');
      final endLog = hubGo.indexOf('func handleGetCountryCode(', startLog);
      final logBlock = hubGo.substring(startLog, endLog);

      expect(logBlock, contains('logSubscriber = log.Subscribe()'));
      expect(logBlock, contains('log.UnSubscribe(logSubscriber)'));
      expect(logBlock, contains('logSubscriberLock.Lock()'));
      expect(logBlock, contains('logSubscriberLock.Unlock()'));
    });

    test('STAB-045: handleMaterializeProfileSnapshot defers closing parsed cfg.Providers and cfg.RuleProviders', () async {
      final hubGo = await File('core/hub.go').readAsString();
      final offlineGo = await File('core/media_offline.go').readAsString();

      expect(offlineGo, contains('isolatedMediaAdapter'));
      expect(offlineGo, contains('.Close()'));

      final matStart = hubGo.indexOf('func handleMaterializeProfileSnapshot(');
      final matEnd = hubGo.indexOf('type providerContentSchema struct', matStart);
      final matBlock = hubGo.substring(matStart, matEnd);

      expect(matBlock, contains('config.Parse(buf)'));
      expect(matBlock, contains('cfg.Providers'));
      expect(matBlock, contains('cfg.RuleProviders'));
      expect(matBlock, contains('defer func()'));
      expect(matBlock, contains('closer.Close()'));
    });

    test('STAB-046: handleGetProxies and handleAsyncTestDelay guard nil providers and default non-positive timeouts to 5000ms', () async {
      final hubGo = await File('core/hub.go').readAsString();

      final gpStart = hubGo.indexOf('func handleGetProxies()');
      final gpProvStart = hubGo.indexOf('for _, p := range providers {', gpStart);
      final gpProvEnd = hubGo.indexOf('hasGlobal := false', gpProvStart);
      final gpProvBlock = hubGo.substring(gpProvStart, gpProvEnd);
      expect(gpProvBlock, contains('p == nil'));
      expect(gpProvBlock, contains('for _, proxy := range p.Proxies()'));

      final tdStart = hubGo.indexOf('func handleAsyncTestDelay(');
      final tdEnd = hubGo.indexOf('func getProxyNameList()', tdStart);
      final tdBlock = hubGo.substring(tdStart, tdEnd);
      expect(tdBlock, contains('params.Timeout <= 0'));
      expect(tdBlock, contains('params.Timeout = 5000'));
      expect(tdBlock, contains('p == nil'));
      expect(tdBlock, contains('recover()'));
    });
  });
}
