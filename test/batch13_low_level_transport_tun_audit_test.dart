import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String relativePath) =>
    File(relativePath).readAsStringSync().replaceAll('\r\n', '\n');

String _slice(String source, String startMarker, String endMarker) {
  final start = source.indexOf(startMarker);
  expect(start, greaterThanOrEqualTo(0), reason: 'Missing marker: $startMarker');
  final end = source.indexOf(endMarker, start + startMarker.length);
  expect(end, greaterThan(start), reason: 'Missing end marker: $endMarker');
  return source.substring(start, end);
}

void main() {
  group('Batch 13 baseline contracts', () {
    test('low-level helpers preserve core defensive invariants after AIDL removal', () {
      expect(
        File('android/service/src/main/java/com/follow/clash/service/CoreChunks.kt').existsSync(),
        isFalse,
      );
      expect(
        File('android/app/src/main/kotlin/com/follow/clash/EventChunks.kt').existsSync(),
        isFalse,
      );

      final coreInvocation = _read(
        'android/app/src/main/kotlin/com/follow/clash/plugins/CoreInvocation.kt',
      );
      final executor = _read(
        'android/service/src/main/java/com/follow/clash/service/ConflatedPolicyExecutor.kt',
      );
      final updateApk = _read(
        'android/app/src/main/kotlin/com/follow/clash/plugins/UpdateApk.kt',
      );
      final registry = _read('core/providerbridge/registry.go');

      expect(coreInvocation, contains('finish.getAndSet(null)'));
      expect(coreInvocation, contains('withTimeoutOrNull(timeoutMs)'));
      expect(executor, contains('Channel<Request<T>>(Channel.CONFLATED)'));
      expect(updateApk, contains('claimed.matchesDigest(sha256)'));
      expect(updateApk, contains('claimed.hasArm64Libraries()'));
      expect(registry, contains('UpdateGuarded('));
    });
  });

  group('Batch 13 low-level transport/JNI/TUN regression guards (STAB-060 ~ STAB-063)', () {
    test(
      'STAB-060: AIDL/chunking/bindServiceFlow are deleted and receiveBroadcastFlow catches IllegalArgumentException on unregister',
      () {
        for (final deleted in [
          'android/service/src/main/java/com/follow/clash/service/CoreChunks.kt',
          'android/app/src/main/kotlin/com/follow/clash/EventChunks.kt',
          'android/common/src/main/java/com/follow/clash/common/Service.kt',
          'android/app/src/main/kotlin/com/follow/clash/Service.kt',
          'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
          'android/service/src/main/aidl/com/follow/clash/service/IRemoteInterface.aidl',
        ]) {
          expect(File(deleted).existsSync(), isFalse, reason: '$deleted should be deleted');
        }

        final ext = _read('android/common/src/main/java/com/follow/clash/common/Ext.kt');
        expect(ext, isNot(contains('bindServiceFlow')));
        expect(ext, isNot(contains('chunkedForAidl')));

        final broadcastFlow = _slice(
          ext,
          'fun Context.receiveBroadcastFlow(',
          'val Long.formatBytes',
        );
        expect(broadcastFlow, contains('unregisterReceiver(receiver)'));
        expect(broadcastFlow, contains('catch (_: IllegalArgumentException)'));
      },
    );

    test(
      'STAB-061: JNI C++ bridge enforces null/OOM/exception checks, detaches/returns safely on attach failure, and returns nullptr in stubs',
      () {
        final jniHelper = _read('android/core/src/main/cpp/jni_helper.cpp');
        final coreCpp = _read('android/core/src/main/cpp/core.cpp');

        final getStr = _slice(
          jniHelper,
          'char *jni_get_string(',
          'jstring jni_new_string(',
        );
        expect(getStr, contains('str == nullptr'));
        expect(getStr, contains('array == nullptr'));
        expect(getStr, contains('ExceptionCheck()'));
        expect(getStr, contains('content == nullptr'));

        final newStr = _slice(
          jniHelper,
          'jstring jni_new_string(',
          'int jni_catch_exception(',
        );
        expect(newStr, contains('str == nullptr'));
        expect(newStr, contains('array == nullptr'));
        expect(newStr, contains('ExceptionCheck()'));

        final attach = _slice(
          jniHelper,
          'void jni_attach_thread(',
          'void jni_detach_thread(',
        );
        expect(attach, isNot(contains('abort()')));
        expect(attach, contains('vm == nullptr'));
        expect(attach, contains('jni->env = nullptr'));
        expect(attach, contains('jni->require_release = 0'));

        final trafficHelper = _slice(
          coreCpp,
          'static jstring to_traffic_jstring(',
          'Java_com_follow_clash_core_Core_getTraffic(',
        );
        expect(trafficHelper, contains('if (traffic == nullptr)'));
        expect(trafficHelper, contains('return new_string("");'));

        final trafficGetters = _slice(
          coreCpp,
          'Java_com_follow_clash_core_Core_getTraffic(',
          'Java_com_follow_clash_core_Core_suspended(',
        );
        expect(
          RegExp(r'return to_traffic_jstring\(env,').allMatches(trafficGetters).length,
          3,
        );

        final resolveProc = _slice(
          coreCpp,
          'call_tun_interface_resolve_process_impl(',
          'static void call_invoke_interface_result_impl(',
        );
        expect(resolveProc, contains('if (env == nullptr)'));
        expect(resolveProc, contains('if (result != nullptr)'));

        final stubSection = coreCpp.substring(coreCpp.indexOf('#else'));
        for (final stubName in [
          'Java_com_follow_clash_core_Core_getTraffic(',
          'Java_com_follow_clash_core_Core_getTotalTraffic(',
          'Java_com_follow_clash_core_Core_getTrafficSnapshot(',
        ]) {
          final idx = stubSection.indexOf(stubName);
          expect(idx, greaterThanOrEqualTo(0));
          final body = stubSection.substring(idx, stubSection.indexOf('}', idx) + 1);
          expect(body, contains('return nullptr;'));
        }
      },
    );

    test(
      'STAB-062: limit.go uses lazy RLIMIT_NOFILE + 10ms cache; protect.go queues pre-VPN sockets; lib.go separates protect/resolveProcess locks; tun.go drops DoT probes; memory purge wired',
      () {
        final limitGo = _read('core/platform/limit.go');
        final protectGo = _read('core/protect.go');
        final libGo = _read('core/lib.go');
        final tunGo = _read('core/tun/tun.go');
        final privateDnsGo = _read('core/tun/private_dns.go');
        final memAndroidGo = _read('core/platform/memory_android.go');
        final memOtherGo = _read('core/platform/memory_other.go');
        final hubGo = _read('core/hub.go');

        expect(limitGo, isNot(contains('panic(')));
        expect(limitGo, contains('fdCeilingValue'));
        expect(limitGo, contains('fdPressureWindow'));
        final shouldBlock = _slice(
          limitGo,
          'func ShouldBlockConnection()',
          'func probeFdPressure()',
        );
        expect(shouldBlock, contains('time.Now()'));
        expect(shouldBlock, contains('fdPressureWindow'));
        expect(shouldBlock, contains('probeFdPressure()'));

        expect(protectGo, contains('type socketProtector struct'));
        expect(protectGo, contains('var socketProtection'));
        expect(protectGo, contains('func (p *socketProtector) activate('));
        expect(protectGo, contains('func (p *socketProtector) deactivate('));

        expect(libGo, isNot(contains('tunCallbackLimit')));
        expect(libGo, contains('protectMu   sync.RWMutex'));
        expect(libGo, contains('resolveMu   sync.RWMutex'));
        expect(libGo, contains('socketProtection.socketControl'));
        expect(libGo, contains('socketProtection.activate('));

        final protectFn = _slice(
          libGo,
          'func (th *TunHandler) handleProtect(',
          'func (th *TunHandler) handleResolveProcess(',
        );
        final resolveFn = _slice(
          libGo,
          'func (th *TunHandler) handleResolveProcess(',
          'func (th *TunHandler) initHook(',
        );
        expect(protectFn, contains('th.protectMu.RLock()'));
        expect(protectFn, isNot(contains('resolveMu')));
        expect(resolveFn, contains('th.resolveMu.RLock()'));
        expect(resolveFn, isNot(contains('protectMu')));

        final stopTun = _slice(
          libGo,
          'func handleStopTun() {',
          'func clearTunHooks() {',
        );
        expect(stopTun, contains('runLock.Unlock()'));
        expect(stopTun, contains('closedHandler.release()'));

        expect(tunGo, contains('wrapPrivateDnsTunnel(tunnel.Tunnel, dns)'));
        expect(privateDnsGo, contains('type privateDnsTunnel struct'));
        expect(privateDnsGo, contains('metadata.DstPort == 853'));

        expect(memAndroidGo, contains('M_PURGE_ALL'));
        expect(memAndroidGo, contains('M_PURGE'));
        expect(memAndroidGo, contains('func PurgeNativeMemory()'));
        expect(memOtherGo, contains('func PurgeNativeMemory()'));
        final forceGc = _slice(
          hubGo,
          'func handleForceGC() {',
          'func handleShutdown() bool {',
        );
        expect(forceGc, contains('platform.PurgeNativeMemory()'));
      },
    );

    test(
      'STAB-063: CoreListeners has bounded timeout and VpnService/CommonService cleanupLocked always unloads and stops via try/finally',
      () {
        final coreListeners = _read(
          'android/service/src/main/java/com/follow/clash/service/CoreListeners.kt',
        );
        final vpnService = _read(
          'android/service/src/main/java/com/follow/clash/service/VpnService.kt',
        );
        final commonService = _read(
          'android/service/src/main/java/com/follow/clash/service/CommonService.kt',
        );

        final invokeLifecycle = coreListeners.substring(
          coreListeners.indexOf('internal suspend fun invokeCoreLifecycleAction('),
        );
        expect(invokeLifecycle, contains('withContext(NonCancellable)'));
        expect(invokeLifecycle, contains('withTimeoutOrNull(timeoutMillis) { deferred.await() }'));
        expect(invokeLifecycle, isNot(contains('suspendCoroutine')));

        for (final source in [vpnService, commonService]) {
          final cleanup = source.substring(
            source.indexOf('private suspend fun cleanupLocked('),
          );
          expect(cleanup, isNot(contains('check(setCoreListeners(false))')));
          expect(cleanup, contains('try {'));
          expect(cleanup, contains('} finally {'));
          final finallyBlock = cleanup.substring(cleanup.indexOf('} finally {'));
          expect(finallyBlock, contains('loader.unload()'));
          expect(finallyBlock, contains('shutdownComplete = true'));
          expect(finallyBlock, contains('if (stopService) stopSelf()'));
        }
      },
    );

    test(
      'privateDnsTunnel satisfies provider/proxydialer/constant Tunnel interfaces and startTUN recovers CGO panics',
      () {
        final privateDnsGo = _read('core/tun/private_dns.go');
        final tunGo = _read('core/tun/tun.go');
        final libGo = _read('core/lib.go');

        expect(privateDnsGo, contains('provider.Tunnel'));
        expect(privateDnsGo, contains('proxydialer.Tunnel'));
        expect(privateDnsGo, contains('_ constant.Tunnel    = (*privateDnsTunnel)(nil)'));
        expect(privateDnsGo, contains('_ provider.Tunnel    = (*privateDnsTunnel)(nil)'));
        expect(privateDnsGo, contains('_ proxydialer.Tunnel = (*privateDnsTunnel)(nil)'));
        expect(
          tunGo,
          contains('sing_tun.New(options, wrapPrivateDnsTunnel(tunnel.Tunnel, dns))'),
        );

        final startTun = _slice(
          libGo,
          'func startTUN(',
          '//export quickSetup',
        );
        expect(startTun, contains('defer recoverCgoPanicWithCleanup("startTUN"'));
        expect(startTun, contains('releaseObject(callback)'));
      },
    );
  });
}
