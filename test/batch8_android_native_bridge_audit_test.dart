import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Batch 8 baseline — Android dual-process & plugin contracts', () {
    test('Core.kt exposes JNI hooks and AndroidManifest declares dual-process services', () async {
      final coreKt = await File(
        'android/core/src/main/java/com/follow/clash/core/Core.kt',
      ).readAsString();
      expect(coreKt, contains('private external fun startTun('));
      expect(coreKt, contains('external fun stopTun()'));
      expect(coreKt, contains('external fun updateDNS('));
      expect(coreKt, contains('System.loadLibrary("core")'));

      final serviceManifest = await File(
        'android/service/src/main/AndroidManifest.xml',
      ).readAsString();
      expect(serviceManifest, contains('RemoteService'));
      expect(serviceManifest, contains('VpnService'));
      expect(serviceManifest, contains('android:process=":remote"'));
    });

    test('VpnService preserves Android VPN systemProxy attachment when enabled', () async {
      final vpnKt = await File(
        'android/service/src/main/java/com/follow/clash/service/VpnService.kt',
      ).readAsString();
      expect(vpnKt, contains('setHttpProxy('));
      expect(vpnKt, contains('ProxyInfo.buildDirectProxy('));
      expect(vpnKt, contains('options.systemProxy'));
    });

    test('CoreInvocation enforces single-terminal callback delivery on timeout/disconnect', () async {
      final invKt = await File(
        'android/app/src/main/kotlin/com/follow/clash/plugins/CoreInvocation.kt',
      ).readAsString();
      expect(invKt, contains('finish.getAndSet(null)'));
      expect(invKt, contains('withTimeoutOrNull(timeoutMs)'));
      expect(invKt, contains('pending.failAll()'.replaceFirst('pending.', '')));
    });
  });

  group('Batch 8 defect reproductions (STAB-039 ~ STAB-042)', () {
    test('STAB-039: InetSocketAddress.createUnresolved always yields null address, making Android Q+ getConnectionOwnerUid unreachable', () async {
      final coreKt = await File(
        'android/core/src/main/java/com/follow/clash/core/Core.kt',
      ).readAsString();
      final vpnKt = await File(
        'android/service/src/main/java/com/follow/clash/service/VpnService.kt',
      ).readAsString();
      final libGo = await File('core/lib.go').readAsString();

      // 1) Core.kt parseInetSocketAddress constructs unresolved addresses.
      final parseStart = coreKt.indexOf('private fun parseInetSocketAddress(');
      final parseEnd = coreKt.indexOf('fun startTun(', parseStart);
      final parseBlock = coreKt.substring(parseStart, parseEnd);
      expect(parseBlock, contains('InetSocketAddress.createUnresolved('));
      expect(parseBlock, isNot(contains('InetAddress.getByName')));
      expect(parseBlock, isNot(contains('InetAddresses.parseNumericAddress')));

      // 2) VpnService.kt resolverProcess requires non-null source.address & target.address
      // before calling getConnectionOwnerUid, and falls back to Go uid (-1 on API >= 29).
      final resStart = vpnKt.indexOf('private fun resolverProcess(');
      final resEnd = vpnKt.indexOf('override fun onLowMemory()', resStart);
      final resBlock = vpnKt.substring(resStart, resEnd);
      expect(resBlock, contains('source.address != null'));
      expect(resBlock, contains('target.address != null'));
      expect(resBlock, contains('getConnectionOwnerUid(protocol, source, target)'));

      // 3) Go core/lib.go passes uid = -1 on API >= 29.
      expect(libGo, contains('uid := -1'));
      expect(libGo, contains('if version < 29'));

      // 4) VpnService.getPackageNameForUid calls .first() instead of .firstOrNull().
      expect(vpnKt, contains('getPackagesForUid(uid)?.first()'));

      // 5) Live JVM proof: java.net.InetSocketAddress.createUnresolved("10.0.0.2", 443).getAddress() == null.
      final tempDir = await Directory.systemTemp.createTemp('stab039_jvm_');
      addTearDown(() => tempDir.delete(recursive: true));
      final javaFile = File('${tempDir.path}/VerifyUnresolved.java');
      await javaFile.writeAsString('''
import java.net.InetSocketAddress;
public class VerifyUnresolved {
  public static void main(String[] args) {
    InetSocketAddress addr = InetSocketAddress.createUnresolved("10.0.0.2", 443);
    System.out.println("address=" + addr.getAddress() + ",unresolved=" + addr.isUnresolved());
  }
}
''');
      final compile = await Process.run('javac', [javaFile.path]);
      expect(compile.exitCode, 0, reason: '${compile.stderr}');
      final run = await Process.run(
        'java',
        ['-cp', tempDir.path, 'VerifyUnresolved'],
      );
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(run.stdout.toString().trim(), 'address=null,unresolved=true');
    });

    test('STAB-040: AppPlugin swallows unknown ActivityResults, leaks notification permission await on detach, and caches packages unsafely', () async {
      final appPlugin = await File(
        'android/app/src/main/kotlin/com/follow/clash/plugins/AppPlugin.kt',
      ).readAsString();

      // Part A: onActivityResult unconditionally returns true for unknown requestCodes.
      final resStart = appPlugin.indexOf('private fun onActivityResult(');
      final resEnd = appPlugin.indexOf(
        'private fun onRequestPermissionsResultListener(',
        resStart,
      );
      final resBlock = appPlugin.substring(resStart, resEnd);
      expect(resBlock, contains('return true'));
      expect(resBlock, isNot(contains('return false')));

      // Part B: onDetachedFromActivity and onDetachedFromEngine resolve pendingVpnConsent
      // and installPermission, but never release requestNotificationCallback.
      final detachEngStart = appPlugin.indexOf('override fun onDetachedFromEngine(');
      final detachEngEnd = appPlugin.indexOf('override fun onAttachedToActivity(', detachEngStart);
      final detachEngBlock = appPlugin.substring(detachEngStart, detachEngEnd);
      expect(detachEngBlock, contains('pendingVpnConsent?.complete(false)'));
      expect(detachEngBlock, isNot(contains('invokeRequestNotificationCallback')));

      final detachActStart = appPlugin.indexOf('override fun onDetachedFromActivity()');
      final detachActEnd = appPlugin.indexOf('private fun onActivityResult(', detachActStart);
      final detachActBlock = appPlugin.substring(detachActStart, detachActEnd);
      expect(detachActBlock, contains('pendingVpnConsent?.complete(false)'));
      expect(detachActBlock, isNot(contains('invokeRequestNotificationCallback')));

      // Part C: packages list is cached forever without synchronization or package-change invalidation.
      final pkgStart = appPlugin.indexOf('private fun getPackages():');
      final pkgEnd = appPlugin.indexOf('private suspend fun getPackagesToJson()', pkgStart);
      final pkgBlock = appPlugin.substring(pkgStart, pkgEnd);
      expect(pkgBlock, contains('if (packages.isNotEmpty()) return packages'));
      expect(pkgBlock, isNot(contains('synchronized')));
    });

    test('STAB-041: ServicePlugin leaks CoroutineScope on detach, Ext.bindServiceFlow lacks unbind guard, and TempActivity leaks scope', () async {
      final servicePlugin = await File(
        'android/app/src/main/kotlin/com/follow/clash/plugins/ServicePlugin.kt',
      ).readAsString();
      final extKt = await File(
        'android/common/src/main/java/com/follow/clash/common/Ext.kt',
      ).readAsString();
      final tempAct = await File(
        'android/app/src/main/kotlin/com/follow/clash/TempActivity.kt',
      ).readAsString();

      // Part A: ServicePlugin onDetachedFromEngine never cancels its CoroutineScope.
      final detachStart = servicePlugin.indexOf('override fun onDetachedFromEngine(');
      final detachEnd = servicePlugin.indexOf('override fun onMethodCall(', detachStart);
      final detachBlock = servicePlugin.substring(detachStart, detachEnd);
      expect(detachBlock, isNot(contains('cancel(')));

      // Part B: ServicePlugin.handleSyncState force-unwraps arguments and lacks try/catch around reply.
      final syncStart = servicePlugin.indexOf('private fun handleSyncState(');
      final syncEnd = servicePlugin.indexOf('fun handleInit(', syncStart);
      final syncBlock = servicePlugin.substring(syncStart, syncEnd);
      expect(syncBlock, contains('call.arguments<String>()!!'));
      expect(syncBlock, isNot(contains('runCatching')));
      expect(syncBlock, isNot(contains('try {')));

      // Part C: Ext.kt bindServiceFlow awaitClose calls unbindService(connection) without try/runCatching.
      final closeStart = extKt.indexOf('awaitClose {');
      final closeStart2 = extKt.indexOf('awaitClose {', closeStart + 1);
      final closeEnd = extKt.indexOf('}.retryWhen', closeStart2);
      final closeBlock = extKt.substring(closeStart2, closeEnd);
      expect(closeBlock, contains('unbindService(connection)'));
      expect(closeBlock, isNot(contains('runCatching')));
      expect(closeBlock, isNot(contains('try {')));

      // Part D: TempActivity delegates CoroutineScope and calls finish() without cancelling scope.
      expect(tempAct, contains('CoroutineScope by CoroutineScope('));
      expect(tempAct, contains('finish()'));
      expect(tempAct, isNot(contains('cancel(')));
    });

    test('STAB-042: SuspendModule omits ACTION_DEVICE_IDLE_MODE_CHANGED and TileService accesses qsTile non-atomically off main thread', () async {
      final suspendKt = await File(
        'android/service/src/main/java/com/follow/clash/service/modules/SuspendModule.kt',
      ).readAsString();
      final tileKt = await File(
        'android/app/src/main/kotlin/com/follow/clash/TileService.kt',
      ).readAsString();

      // Part A: SuspendModule only registers SCREEN_ON / SCREEN_OFF, never DEVICE_IDLE_MODE_CHANGED.
      expect(suspendKt, contains('ACTION_SCREEN_ON'));
      expect(suspendKt, contains('ACTION_SCREEN_OFF'));
      expect(suspendKt, isNot(contains('ACTION_DEVICE_IDLE_MODE_CHANGED')));

      // Part B: TileService collects on Dispatchers.Default and touches qsTile non-atomically without Main dispatch.
      expect(tileKt, contains('Dispatchers.Default'));
      expect(tileKt, isNot(contains('Dispatchers.Main')));
      expect(tileKt, contains('if (qsTile != null)'));
      expect(tileKt, contains('qsTile.updateTile()'));
    });
  });
}
