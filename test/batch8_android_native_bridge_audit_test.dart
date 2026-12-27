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
  group('Batch 8 baseline — Android single-process & plugin contracts', () {
    test('Core.kt exposes JNI hooks and AndroidManifest declares single-process services', () {
      final coreKt = _read('android/core/src/main/java/com/follow/clash/core/Core.kt');
      expect(coreKt, contains('private external fun startTun('));
      expect(coreKt, contains('external fun stopTun()'));
      expect(coreKt, contains('external fun updateDNS('));
      expect(coreKt, contains('System.loadLibrary("core")'));

      final serviceManifest = _read('android/service/src/main/AndroidManifest.xml');
      expect(serviceManifest, contains('VpnService'));
      expect(serviceManifest, contains('CommonService'));
      expect(serviceManifest, isNot(contains('RemoteService')));
      expect(serviceManifest, isNot(contains('android:process=":remote"')));
    });

    test('VpnService preserves Android VPN systemProxy attachment when enabled', () {
      final vpnKt = _read('android/service/src/main/java/com/follow/clash/service/VpnService.kt');
      expect(vpnKt, contains('setHttpProxy('));
      expect(vpnKt, contains('ProxyInfo.buildDirectProxy('));
      expect(vpnKt, contains('options.systemProxy'));
    });

    test('CoreInvocation enforces single-terminal callback delivery on timeout/disconnect', () {
      final invKt = _read('android/app/src/main/kotlin/com/follow/clash/plugins/CoreInvocation.kt');
      expect(invKt, contains('finish.getAndSet(null)'));
      expect(invKt, contains('withTimeoutOrNull(timeoutMs)'));
      expect(invKt, contains('failAll()'));
    });
  });

  group('Batch 8 regression guards (STAB-039 ~ STAB-042)', () {
    test('STAB-039: Core.kt resolves numeric IP literals for getConnectionOwnerUid and VpnService uses firstOrNull', () async {
      final coreKt = _read('android/core/src/main/java/com/follow/clash/core/Core.kt');
      final vpnKt = _read('android/service/src/main/java/com/follow/clash/service/VpnService.kt');
      final libGo = _read('core/lib.go');

      final toAddrBlock = _slice(coreKt, 'private fun toInetSocketAddress(', 'internal fun parseInetSocketAddress(');
      expect(toAddrBlock, contains('isNumericIpLiteral(host)'));
      expect(toAddrBlock, contains('InetAddress.getByName(host)'));
      expect(toAddrBlock, contains('InetSocketAddress(resolved, safePort)'));

      final resBlock = _slice(vpnKt, 'private fun resolverProcess(', 'fun applyUnderlyingNetworkMode(');
      expect(resBlock, contains('source.address != null'));
      expect(resBlock, contains('target.address != null'));
      expect(resBlock, contains('getConnectionOwnerUid(protocol, source, target)'));
      expect(vpnKt, contains('getPackagesForUid(uid)?.firstOrNull()'));
      expect(vpnKt, isNot(contains('getPackagesForUid(uid)?.first()')));

      expect(libGo, contains('uid := -1'));
      expect(libGo, contains('if version < 29'));

      final tempDir = await Directory.systemTemp.createTemp('stab039_jvm_');
      addTearDown(() => tempDir.delete(recursive: true));
      final javaFile = File('${tempDir.path}/VerifyResolved.java');
      await javaFile.writeAsString('''
import java.net.InetAddress;
import java.net.InetSocketAddress;
public class VerifyResolved {
  public static void main(String[] args) throws Exception {
    InetAddress resolved = InetAddress.getByName("10.0.0.2");
    InetSocketAddress addr = new InetSocketAddress(resolved, 443);
    System.out.println("address=" + addr.getAddress().getHostAddress() + ",unresolved=" + addr.isUnresolved());
  }
}
''');
      final compile = await Process.run('javac', [javaFile.path]);
      expect(compile.exitCode, 0, reason: '${compile.stderr}');
      final run = await Process.run('java', ['-cp', tempDir.path, 'VerifyResolved']);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(run.stdout.toString().trim(), 'address=10.0.0.2,unresolved=false');
    });

    test('STAB-040: AppPlugin returns false on unknown ActivityResult, releases waiters on detach/config-change, and synchronizes package cache', () {
      final appPlugin = _read('android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt');

      final resBlock = _slice(
        appPlugin,
        'private fun onActivityResult(',
        'private fun onRequestPermissionsResultListener(',
      );
      expect(resBlock, contains('INSTALL_PERMISSION_REQUEST_CODE'));
      expect(resBlock, contains('VPN_PERMISSION_REQUEST_CODE'));
      expect(resBlock, contains('return false'));

      final releaseBlock = _slice(
        appPlugin,
        'private fun releasePendingActivityRequests()',
        'override fun onDetachedFromEngine(',
      );
      expect(releaseBlock, contains('pendingVpnConsent?.complete(false)'));
      expect(releaseBlock, contains('invokeRequestNotificationCallback()'));
      expect(releaseBlock, contains('finishInstallPermission(false)'));

      final detachEngBlock = _slice(appPlugin, 'override fun onDetachedFromEngine(', 'override fun onAttachedToActivity(');
      expect(detachEngBlock, contains('releasePendingActivityRequests()'));

      final detachCfgBlock = _slice(appPlugin, 'override fun onDetachedFromActivityForConfigChanges()', 'override fun onReattachedToActivityForConfigChanges(');
      expect(detachCfgBlock, contains('releasePendingActivityRequests()'));

      final detachActBlock = _slice(appPlugin, 'override fun onDetachedFromActivity()', 'private fun onActivityResult(');
      expect(detachActBlock, contains('releasePendingActivityRequests()'));

      final pkgBlock = _slice(appPlugin, 'private fun getPackages(', 'private suspend fun getPackagesToJson(');
      expect(pkgBlock, contains('synchronized(packagesLock)'));
      expect(pkgBlock, contains('refresh'));
    });

    test('STAB-041: ServicePlugin cuts over to single-process controllers, cancels scope on detach, and handles syncState null-safely', () {
      final servicePlugin = _read('android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt');
      final extKt = _read('android/common/src/main/java/com/follow/clash/common/Ext.kt');
      final tempAct = _read('android/app/src/main/kotlin/com/follow/clash/TempActivity.kt');

      expect(servicePlugin, isNot(contains('com.follow.clash.Service')));
      expect(servicePlugin, isNot(contains('com.follow.clash.State')));
      expect(servicePlugin, isNot(contains('RunTimeProbe')));
      expect(servicePlugin, isNot(contains('SessionPresence')));

      final detachBlock = _slice(servicePlugin, 'override fun onDetachedFromEngine(', 'override fun onMethodCall(');
      expect(detachBlock, contains('Core.callSetEventListener(null)'));
      expect(detachBlock, contains('pendingCoreInvocations.failAll()'));
      expect(detachBlock, contains('cancel()'));

      final syncBlock = _slice(servicePlugin, 'private fun handleSyncState(', 'fun handleInit(');
      expect(syncBlock, isNot(contains('call.arguments<String>()!!')));
      expect(syncBlock, contains('call.arguments as? String'));
      expect(syncBlock, contains('runCatching'));

      expect(extKt, isNot(contains('bindServiceFlow')));
      expect(tempAct, contains('GlobalState.launch'));
      expect(tempAct, isNot(contains('CoroutineScope by')));
    });

    test('STAB-042: SuspendModule monitors ACTION_DEVICE_IDLE_MODE_CHANGED and TileService updates qsTile atomically on Main', () {
      final suspendKt = _read('android/service/src/main/java/com/follow/clash/service/modules/SuspendModule.kt');
      final tileKt = _read('android/app/src/main/kotlin/com/follow/clash/TileService.kt');

      expect(suspendKt, contains('ACTION_SCREEN_ON'));
      expect(suspendKt, contains('ACTION_SCREEN_OFF'));
      expect(suspendKt, contains('ACTION_DEVICE_IDLE_MODE_CHANGED'));

      expect(tileKt, contains('Dispatchers.Main.immediate'));
      expect(tileKt, isNot(contains('Dispatchers.Default')));
      expect(tileKt, contains('qsTile?.apply'));
      expect(tileKt, contains('updateTile()'));
    });
  });
}
