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
    test('low-level helpers preserve core defensive invariants', () {
      final chunks = _read(
        'android/service/src/main/java/com/follow/clash/service/CoreChunks.kt',
      );
      final eventChunks = _read(
        'android/app/src/main/kotlin/com/follow/clash/EventChunks.kt',
      );
      final executor = _read(
        'android/service/src/main/java/com/follow/clash/service/ConflatedPolicyExecutor.kt',
      );
      final updateApk = _read(
        'android/app/src/main/kotlin/com/follow/clash/plugins/UpdateApk.kt',
      );
      final registry = _read('core/providerbridge/registry.go');

      expect(chunks, contains('withTimeoutOrNull(totalMs)'));
      expect(chunks, contains('withTimeoutOrNull(ackMs)'));
      expect(eventChunks, contains('pending.size >= 64'));
      expect(eventChunks, contains('delay(expiryMs)'));
      expect(executor, contains('Channel<Request<T>>(Channel.CONFLATED)'));
      expect(updateApk, contains('claimed.matchesDigest(sha256)'));
      expect(updateApk, contains('claimed.hasArm64Libraries()'));
      expect(registry, contains('UpdateGuarded('));
    });
  });

  group('Batch 13 low-level transport/JNI/TUN audit (STAB-060 ~ STAB-063)', () {
    test(
      'STAB-060: bindServiceFlow omits onBindingDied/onNullBinding, receiveBroadcastFlow lacks unregister guard, useService caches disconnect, and empty chunkedForAidl fails',
      () {
        final ext = _read(
          'android/common/src/main/java/com/follow/clash/common/Ext.kt',
        );
        final commonService = _read(
          'android/common/src/main/java/com/follow/clash/common/Service.kt',
        );
        final appService = _read(
          'android/app/src/main/kotlin/com/follow/clash/Service.kt',
        );
        final coreChunks = _read(
          'android/service/src/main/java/com/follow/clash/service/CoreChunks.kt',
        );
        final remoteService = _read(
          'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
        );

        final bindFlow = _slice(
          ext,
          'fun <reified T : IBinder> Context.bindServiceFlow(',
          'val Long.formatBytes',
        );
        expect(bindFlow, contains('override fun onServiceDisconnected('));
        expect(bindFlow, isNot(contains('override fun onBindingDied(')));
        expect(bindFlow, isNot(contains('override fun onNullBinding(')));

        final broadcastFlow = _slice(
          ext,
          'fun Context.receiveBroadcastFlow(',
          'inline fun <reified T : IBinder> Context.bindServiceFlow(',
        );
        expect(broadcastFlow, contains('awaitClose { unregisterReceiver(receiver) }'));
        expect(broadcastFlow, isNot(contains('IllegalArgumentException')));

        final useService = _slice(
          commonService,
          'suspend inline fun <R> useService(',
          'fun unbind()',
        );
        expect(useService, contains('val state = serviceState.filterNotNull().first()'));
        expect(useService, contains('?: throw Exception(state.second)'));
        expect(useService, isNot(contains('bind()')));

        // Only getSessionSnapshot re-calls delegate.bind() after a disconnect.
        final bindCalls = RegExp(r'delegate\.bind\(\)').allMatches(appService).length;
        expect(bindCalls, 2); // Service.bind() + getSessionSnapshot()

        final chunked = _slice(
          ext,
          'fun String.chunkedForAidl(',
          'fun <T : List<ByteArray>> T.formatString(',
        );
        expect(chunked, contains('while (index < total)'));
        expect(coreChunks, contains('chunks.isNotEmpty()'));
        final forwardResult = _slice(
          remoteService,
          'private fun forwardCoreResult(',
          'override fun quickSetup(',
        );
        expect(forwardResult, contains('val chunks = payload?.chunkedForAidl().orEmpty()'));
        expect(forwardResult, contains('if (!sent) callback.onResult(null, true, null)'));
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

        final trafficGetters = _slice(
          coreCpp,
          'Java_com_follow_clash_core_Core_getTraffic(',
          'Java_com_follow_clash_core_Core_suspended(',
        );
        expect(
          RegExp(r'if \(traffic == nullptr\)\s*\{\s*return nullptr;\s*\}')
              .allMatches(trafficGetters)
              .length,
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

        expect(tunGo, contains('type privateDnsTunnel struct'));
        expect(tunGo, contains('metadata.DstPort == 853'));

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
      'STAB-063: CoreListeners waits without timeout in NonCancellable and cleanupLocked throws before loader.unload()/stopSelf() when stopListener fails',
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
        expect(invokeLifecycle, contains('suspendCoroutine { continuation ->'));
        expect(invokeLifecycle, isNot(contains('withTimeout')));

        for (final source in [vpnService, commonService]) {
          final cleanup = source.substring(
            source.indexOf('private suspend fun cleanupLocked('),
          );
          final checkIdx = cleanup.indexOf('check(setCoreListeners(false))');
          final unloadIdx = cleanup.indexOf('loader.unload()');
          final stopSelfIdx = cleanup.indexOf('if (stopService) stopSelf()');
          expect(checkIdx, greaterThanOrEqualTo(0));
          expect(unloadIdx, greaterThan(checkIdx));
          expect(stopSelfIdx, greaterThan(unloadIdx));
        }
      },
    );
  });
}
