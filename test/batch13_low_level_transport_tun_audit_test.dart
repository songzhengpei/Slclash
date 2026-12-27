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
      'STAB-061: JNI C++ bridge lacks null/OOM/exception checks, aborts on attach failure, and has non-returning stubs',
      () {
        final jniHelper = _read('android/core/src/main/cpp/jni_helper.cpp');
        final coreCpp = _read('android/core/src/main/cpp/core.cpp');

        final getStr = _slice(
          jniHelper,
          'char *jni_get_string(',
          'jstring jni_new_string(',
        );
        expect(getStr, isNot(contains('str == nullptr')));
        expect(getStr, isNot(contains('array == nullptr')));
        expect(getStr, isNot(contains('ExceptionCheck')));
        expect(getStr, isNot(contains('content == nullptr')));

        final newStr = _slice(
          jniHelper,
          'jstring jni_new_string(',
          'int jni_catch_exception(',
        );
        expect(newStr, isNot(contains('str == nullptr')));
        expect(newStr, isNot(contains('array == nullptr')));
        expect(newStr, isNot(contains('ExceptionCheck')));

        final attach = _slice(
          jniHelper,
          'void jni_attach_thread(',
          'void jni_detach_thread(',
        );
        expect(attach, contains('abort();'));

        final stubSection = coreCpp.substring(coreCpp.indexOf('#else'));
        final getTrafficStub = _slice(
          stubSection,
          'Java_com_follow_clash_core_Core_getTraffic(',
          'Java_com_follow_clash_core_Core_getTotalTraffic(',
        );
        expect(getTrafficStub, isNot(contains('return ')));
      },
    );

    test(
      'STAB-062: limit.go pins soft RLIMIT_NOFILE in init() and dups per dial; lib.go shares tunCallbackLimit=4 across protect & resolveProcess and drains under tunLock+runLock',
      () {
        final limitGo = _read('core/platform/limit.go');
        final libGo = _read('core/lib.go');

        expect(limitGo, contains('panic(err.Error())'));
        expect(limitGo, contains('maxFdCount = int(limit.Cur)'));
        expect(limitGo, contains('maxFdCount = maxFdCount / 4 * 3'));
        expect(limitGo, isNot(contains('Setrlimit')));
        final shouldBlock = limitGo.substring(
          limitGo.indexOf('func ShouldBlockConnection()'),
        );
        expect(shouldBlock, contains('syscall.Dup(nullFd)'));
        expect(shouldBlock, isNot(contains('time.Now')));

        expect(libGo, contains('const tunCallbackLimit = 4'));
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
        expect(protectFn, contains('th.limit.Acquire(context.Background(), 1)'));
        expect(resolveFn, contains('th.limit.Acquire(context.Background(), 1)'));

        final stopTun = _slice(
          libGo,
          'func handleStopTun() {',
          'func clearTunHooks() {',
        );
        final closeFn = _slice(
          libGo,
          'func (th *TunHandler) close() {',
          'func (th *TunHandler) handleProtect(',
        );
        expect(stopTun, contains('tunLock.Lock()'));
        expect(stopTun, contains('runLock.Lock()'));
        expect(stopTun, contains('closeTunLocked()'));
        expect(closeFn, contains('th.limit.Acquire(context.Background(), tunCallbackLimit)'));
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
