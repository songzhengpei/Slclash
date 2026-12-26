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

  group('Batch 9 defect reproductions (STAB-043 ~ STAB-046)', () {
    test('STAB-043: handleChangeProxy, quickSetup, updateConfigLocked and handleGetCountryCode lack panic/nil guards', () async {
      final hubGo = await File('core/hub.go').readAsString();
      final libGo = await File('core/lib.go').readAsString();
      final commonGo = await File('core/common.go').readAsString();

      // Part A: handleChangeProxy spawns an unrecovered goroutine, dereferences
      // *params.GroupName / *params.ProxyName without nil checks, and asserts group.(*adapter.Proxy).
      final cpStart = hubGo.indexOf('func handleChangeProxy(');
      final cpEnd = hubGo.indexOf('func handleGetTraffic(', cpStart);
      final cpBlock = hubGo.substring(cpStart, cpEnd);
      expect(cpBlock, contains('go func()'));
      expect(cpBlock, isNot(contains('recover()')));
      expect(cpBlock, contains('*params.GroupName'));
      expect(cpBlock, contains('*params.ProxyName'));
      expect(cpBlock, isNot(contains('params.GroupName == nil')));
      expect(cpBlock, contains('group.(*adapter.Proxy)'));

      // Part B: quickSetup CGO export spawns goroutine without recover().
      final qsStart = libGo.indexOf('func quickSetup(');
      final qsEnd = libGo.indexOf('//export setEventListener', qsStart);
      final qsBlock = libGo.substring(qsStart, qsEnd);
      expect(qsBlock, contains('go func()'));
      expect(qsBlock, isNot(contains('recover()')));

      // Part C: updateConfigLocked dereferences currentConfig.General without nil check.
      final ucStart = commonGo.indexOf('func updateConfigLocked(');
      final ucEnd = commonGo.indexOf('if params.AllowLan != nil', ucStart);
      final ucHeader = commonGo.substring(ucStart, ucEnd);
      expect(ucHeader, contains('currentConfig.General'));
      expect(ucHeader, isNot(contains('currentConfig == nil')));

      // Part D: handleGetCountryCode spawns unrecovered goroutine and does not guard net.ParseIP(ip) == nil.
      final ccStart = hubGo.indexOf('func handleGetCountryCode(');
      final ccEnd = hubGo.indexOf('func handleGetMemory(', ccStart);
      final ccBlock = hubGo.substring(ccStart, ccEnd);
      expect(ccBlock, contains('go func()'));
      expect(ccBlock, isNot(contains('recover()')));
      expect(ccBlock, contains('LookupCode(net.ParseIP(ip))'));
    });

    test('STAB-044: handleStartLog and handleStopLog mutate global logSubscriber without any mutex', () async {
      final hubGo = await File('core/hub.go').readAsString();

      final startLog = hubGo.indexOf('func handleStartLog()');
      final endLog = hubGo.indexOf('func handleGetCountryCode(', startLog);
      final logBlock = hubGo.substring(startLog, endLog);

      expect(logBlock, contains('logSubscriber = log.Subscribe()'));
      expect(logBlock, contains('log.UnSubscribe(logSubscriber)'));
      // Bug: neither runLock nor a dedicated log lock protects logSubscriber.
      expect(logBlock, isNot(contains('.Lock()')));
      expect(logBlock, isNot(contains('sync.Mutex')));
    });

    test('STAB-045: handleMaterializeProfileSnapshot runs full config.Parse without closing Providers or isolating global-DNS adapters', () async {
      final hubGo = await File('core/hub.go').readAsString();
      final offlineGo = await File('core/media_offline.go').readAsString();

      // Confirm media_offline.go explicitly guards against both hazards.
      expect(offlineGo, contains('isolatedMediaAdapter'));
      expect(offlineGo, contains('.Close()'));

      // Bug: handleMaterializeProfileSnapshot calls config.Parse(buf) and returns
      // without closing cfg.Providers / cfg.RuleProviders or filtering adapters.
      final matStart = hubGo.indexOf('func handleMaterializeProfileSnapshot(');
      final matEnd = hubGo.indexOf('type providerContentSchema struct', matStart);
      final matBlock = hubGo.substring(matStart, matEnd);

      expect(matBlock, contains('config.Parse(buf)'));
      expect(matBlock, isNot(contains('.Close()')));
      expect(matBlock, isNot(contains('isolatedMediaAdapter')));
    });

    test('STAB-046: handleGetProxies and handleAsyncTestDelay omit nil-provider guards and zero-timeout fallback', () async {
      final hubGo = await File('core/hub.go').readAsString();

      // Part A: handleGetProxies provider loop lacks `if p == nil` guard
      // (unlike proxiesCacheSourcesChanged right below it).
      final gpStart = hubGo.indexOf('func handleGetProxies()');
      final gpProvStart = hubGo.indexOf('for _, p := range providers {', gpStart);
      final gpProvEnd = hubGo.indexOf('hasGlobal := false', gpProvStart);
      final gpProvBlock = hubGo.substring(gpProvStart, gpProvEnd);
      expect(gpProvBlock, contains('for _, proxy := range p.Proxies()'));
      expect(gpProvBlock, isNot(contains('p == nil')));

      // Part B: handleAsyncTestDelay lacks `p == nil` guard and `params.Timeout <= 0` default.
      final tdStart = hubGo.indexOf('func handleAsyncTestDelay(');
      final tdEnd = hubGo.indexOf('func getProxyNameList()', tdStart);
      final tdBlock = hubGo.substring(tdStart, tdEnd);
      expect(tdBlock, contains('time.Duration(params.Timeout)'));
      expect(tdBlock, isNot(contains('Timeout <= 0')));
      expect(tdBlock, isNot(contains('p == nil')));
      expect(tdBlock, isNot(contains('recover()')));
    });
  });
}
