import 'dart:io';

import 'package:fl_clash/common/network_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Batch 11 baseline — network handover & DNS recovery contracts', () {
    test('NetworkMatcher validates IPv4 / CIDR matching for trusted LAN detection', () {
      expect(NetworkMatcher.matches('192.168.1.42', const ['192.168.1.0/24']), isTrue);
      expect(NetworkMatcher.matches('10.0.0.5', const ['192.168.1.0/24']), isFalse);
      expect(NetworkMatcher.matches('192.168.1.1', const ['192.168.1.1']), isTrue);
      expect(NetworkMatcher.matches('0192.168.1.1', const ['192.168.1.0/24']), isFalse);
      expect(NetworkMatcher.matches('192.168.1.1', const ['192.168.1.0/33']), isFalse);
    });

    test('NetworkDnsUpdates distinguishes null vs empty replacement and tracks lost source', () async {
      final dnsUpdatesKt = await File(
        'android/service/src/main/java/com/follow/clash/service/modules/NetworkDnsUpdates.kt',
      ).readAsString();
      expect(dnsUpdatesKt, contains('val next = known ?: if (ownerLost) emptyList() else null'));
      expect(dnsUpdatesKt, contains('fun deactivate(): NetworkDnsUpdate'));
      expect(dnsUpdatesKt, contains('networkChanged = true'));

      final genKt = await File(
        'android/service/src/main/java/com/follow/clash/service/modules/NetworkUpdateGeneration.kt',
      ).readAsString();
      expect(genKt, contains('@Synchronized'));
      expect(genKt, contains('fun enqueue(send: (Long) -> Boolean)'));
    });

    test('dns-network-handover.patch isolates Resolver cache, singleflight, and DoH/DoT/DoQ transports', () async {
      final dnsPatch = await File(
        'core/patches/mihomo/dns-network-handover.patch',
      ).readAsString();
      expect(dnsPatch, contains('var systemResolver atomic.Pointer[[]dnsClient]'));
      expect(dnsPatch, contains('r.cacheNetwork != network'));
      expect(dnsPatch, contains('r.group.Reset()'));
      expect(dnsPatch, contains('newNetworkDNSClient('));
    });
  });

  group('Batch 11 defect reproductions (STAB-052 ~ STAB-055)', () {
    test('STAB-052: NetworkObserveModule is owned by non-foreground RemoteService and onDestroy uninstalls it and wipes system DNS even while keeping VPN RUNNING', () async {
      final remoteKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
      ).readAsString()).replaceAll('\r\n', '\n');
      final vpnKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/VpnService.kt',
      ).readAsString()).replaceAll('\r\n', '\n');
      final netObsKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt',
      ).readAsString()).replaceAll('\r\n', '\n');

      // 1) VpnService loader installs only NotificationModule and SuspendModule, NOT NetworkObserveModule.
      final loaderStart = vpnKt.indexOf('private val loader = moduleLoader {');
      final loaderEnd = vpnKt.indexOf('private var startupFailure', loaderStart);
      final loaderBlock = vpnKt.substring(loaderStart, loaderEnd);
      expect(loaderBlock, contains('install(NotificationModule(self))'));
      expect(loaderBlock, contains('install(SuspendModule(self))'));
      expect(loaderBlock, isNot(contains('NetworkObserveModule')));

      // 2) RemoteService.onDestroy unconditionally uninstalls networkObserveModule BEFORE checking keepsRemoteService(RUNNING).
      final destroyStart = remoteKt.indexOf('override fun onDestroy()');
      final destroyEnd = remoteKt.indexOf('companion object {', destroyStart);
      final destroyBlock = remoteKt.substring(destroyStart, destroyEnd);
      final uninstallIdx = destroyBlock.indexOf('networkObserveModule.uninstall()');
      final keepVpnIdx = destroyBlock.indexOf('if (SessionState.keepsRemoteService(State.snapshot.state))');
      expect(uninstallIdx, greaterThan(0));
      expect(keepVpnIdx, greaterThan(uninstallIdx));

      // 3) NetworkObserveModule.onUninstall unregisters callback AND wipes core system DNS via deactivate() -> Core.updateDNS("", true).
      final onUninstStart = netObsKt.indexOf('override suspend fun onUninstall()');
      final onUninstBlock = netObsKt.substring(onUninstStart);
      expect(onUninstBlock, contains('unregisterNetworkCallback(callback)'));
      expect(onUninstBlock, contains('val change = dnsUpdates.deactivate()'));
      expect(onUninstBlock, contains('Core.updateDNS(change.servers, change.networkChanged)'));
    });

    test('STAB-053: NetworkObserveModule uses connectivity.activeNetwork (VPN itself) without registerBestMatchingNetworkCallback and compares raw temporary IPv6 addresses', () async {
      final netObsKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt',
      ).readAsString()).replaceAll('\r\n', '\n');
      final recKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/modules/NetworkConnectionRecovery.kt',
      ).readAsString()).replaceAll('\r\n', '\n');

      // 1) Uses registerNetworkCallback + connectivity.activeNetwork (which is the VPN handle when RUNNING) instead of registerBestMatchingNetworkCallback.
      expect(netObsKt, contains('connectivity?.registerNetworkCallback(request, callback)'));
      expect(netObsKt, isNot(contains('registerBestMatchingNetworkCallback')));
      expect(netObsKt, contains('selectOutboundNetwork(internetCandidates, connectivity?.activeNetwork?.networkHandle)'));
      expect(recKt, contains('compareBy<OutboundNetworkPath> { it.networkId != defaultNetworkId }'));
      expect(recKt, contains('.thenBy { physicalNetworkRank(it.transport, available = true) }'));

      // 2) outboundAddresses records raw hostAddress strings without masking IFA_F_TEMPORARY IPv6 privacy addresses.
      final obsStart = netObsKt.indexOf('fun observeLink(');
      final obsEnd = netObsKt.indexOf('private fun NetworkInfo.observeLink(', obsStart);
      final obsBlock = netObsKt.substring(obsStart, obsEnd);
      expect(obsBlock, contains('outboundAddresses = addresses.mapNotNull'));
      expect(obsBlock, contains('it.takeUnless(InetAddress::isLinkLocalAddress)?.hostAddress'));
      expect(obsBlock, isNot(contains('IFA_F_TEMPORARY')));
      expect(obsBlock, isNot(contains('prefixLength')));

      // 3) setUnderlyingNetworks is completely commented out (cross-ref STAB-001).
      final underStart = netObsKt.indexOf('fun setUnderlyingNetworks(network: Network)');
      final underEnd = netObsKt.indexOf('override suspend fun onUninstall()', underStart);
      final underBlock = netObsKt.substring(underStart, underEnd);
      expect(underBlock, contains('//        if (service is VpnService'));
    });

    test('STAB-054: core/dns_handover.go skips ClearCache/ResetConnection when networkChanged==true, and RemoteService gates handover cleanup on SmartPause closeConnections', () async {
      final dnsHandoverGo = await File('core/dns_handover.go').readAsString();
      final dnsPatch = await File(
        'core/patches/mihomo/dns-network-handover.patch',
      ).readAsString();
      final remoteKt = (await File(
        'android/service/src/main/java/com/follow/clash/service/RemoteService.kt',
      ).readAsString()).replaceAll('\r\n', '\n');

      // 1) handleUpdateDns uses mutually exclusive if (networkChanged) / else if (value != nil),
      // so ClearCache() and resolver.ResetConnection() are skipped whenever networkChanged == true.
      expect(dnsHandoverGo, contains('if networkChanged {'));
      expect(dnsHandoverGo, contains('} else if value != nil {'));
      final netBranch = dnsHandoverGo.substring(
        dnsHandoverGo.indexOf('if networkChanged {'),
        dnsHandoverGo.indexOf('} else if value != nil {'),
      );
      expect(netBranch, contains('dialer.AdvanceNetworkGeneration()'));
      expect(netBranch, isNot(contains('ClearCache()')));
      expect(netBranch, isNot(contains('resolver.ResetConnection()')));

      // 2) dns-network-handover.patch wraps tls/https/quic in newNetworkDNSClient, leaving default/dhcp/system unwrapped.
      final transStart = dnsPatch.indexOf('func transform(');
      final transEnd = dnsPatch.indexOf('diff --git a/dns/network_client.go', transStart);
      final transBlock = dnsPatch.substring(transStart, transEnd);
      expect(transBlock, contains('newDoTClient('));
      expect(transBlock, contains('newDoHClient('));
      expect(transBlock, contains('newDoQ('));
      expect(transBlock, contains('default:\n \t\t\tc = newClient('));

      // 3) RemoteService.maybeRecoverNetworkConnections gates resetConnections + closeConnections on smartPauseConfig.closeConnections.
      final recStart = remoteKt.indexOf('private suspend fun maybeRecoverNetworkConnections(');
      final recEnd = remoteKt.indexOf('private fun mayActivateRuntime()', recStart);
      final recBlock = remoteKt.substring(recStart, recEnd);
      expect(recBlock, contains('closeConnections = config.closeConnections'));
      expect(recBlock, contains('coreLifecycleAction("resetConnections")'));
      expect(recBlock, contains('coreLifecycleAction("closeConnections")'));
    });

    test('STAB-055: handover patches omit WireGuard/H2/MASQUE, retire pools lazily without closing half-open streams, hold mutex across create(), and return bare ErrChanged', () async {
      final protoPatch = await File(
        'core/patches/mihomo/protocol-network-handover.patch',
      ).readAsString();
      final anytlsPatch = await File(
        'core/patches/mihomo/anytls-network-handover.patch',
      ).readAsString();
      final dialPatch = await File(
        'core/patches/mihomo/dial-budget.patch',
      ).readAsString();

      // 1) WireGuard, HTTP/2 vmess transport, and MASQUE are not patched for network generation handover.
      expect(protoPatch, isNot(contains('adapter/outbound/wireguard.go')));
      expect(protoPatch, isNot(contains('transport/vmess/h2.go')));
      expect(protoPatch, isNot(contains('adapter/outbound/masque.go')));

      // 2) networkpath.Pool keeps retired clients alive indefinitely while refs > 0 and calls p.create() under p.mu.Lock().
      final acqStart = protoPatch.indexOf('func (p *Pool[T]) acquire()');
      final acqEnd = protoPatch.indexOf('func (p *Pool[T]) release(', acqStart);
      final acqBlock = protoPatch.substring(acqStart, acqEnd);
      expect(acqBlock, contains('p.mu.Lock()'));
      expect(acqBlock, contains('if old.refs == 0 {'));
      expect(acqBlock, contains('value, err := p.create()'));

      // 3) anytls CreateStream returns errNetworkChanged without a single retry on the new epoch.
      expect(anytlsPatch, contains('if epoch != networkEpoch.Load() {\n+\t\tsession.Close()\n+\t\treturn nil, errNetworkChanged'));

      // 4) dial-budget.patch still passes context.Background() into resolveMetadata for handleUDPConn and handleTCPConn.
      expect(dialPatch, contains('+			proxy, rule, err := resolveMetadata(context.Background(), metadata)'));
      expect(dialPatch, contains('+	proxy, rule, err := resolveMetadata(context.Background(), metadata)'));
    });
  });
}
