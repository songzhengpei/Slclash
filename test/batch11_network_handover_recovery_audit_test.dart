import 'dart:io';

import 'package:fl_clash/common/network_matcher.dart';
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
  group('Batch 11 baseline — network handover & DNS recovery contracts', () {
    test('NetworkMatcher validates IPv4 / CIDR matching for trusted LAN detection', () {
      expect(NetworkMatcher.matches('192.168.1.42', const ['192.168.1.0/24']), isTrue);
      expect(NetworkMatcher.matches('10.0.0.5', const ['192.168.1.0/24']), isFalse);
      expect(NetworkMatcher.matches('192.168.1.1', const ['192.168.1.1']), isTrue);
      expect(NetworkMatcher.matches('0192.168.1.1', const ['192.168.1.0/24']), isFalse);
      expect(NetworkMatcher.matches('192.168.1.1', const ['192.168.1.0/33']), isFalse);
    });

    test('NetworkDnsUpdates distinguishes null vs empty replacement and tracks lost source', () {
      final dnsUpdatesKt = _read('android/service/src/main/java/com/follow/clash/service/modules/NetworkDnsUpdates.kt');
      expect(dnsUpdatesKt, contains('val next = known ?: if (ownerLost) emptyList() else null'));
      expect(dnsUpdatesKt, contains('fun deactivate(): NetworkDnsUpdate'));
      expect(dnsUpdatesKt, contains('networkChanged = true'));

      final genKt = _read('android/service/src/main/java/com/follow/clash/service/modules/NetworkUpdateGeneration.kt');
      expect(genKt, contains('@Synchronized'));
      expect(genKt, contains('fun enqueue(send: (Long) -> Boolean)'));
    });

    test('dns-network-handover.patch isolates Resolver cache, singleflight, and DoH/DoT/DoQ transports', () {
      final dnsPatch = _read('core/patches/mihomo/dns-network-handover.patch');
      expect(dnsPatch, contains('var systemResolver atomic.Pointer[[]dnsClient]'));
      expect(dnsPatch, contains('r.cacheNetwork != network'));
      expect(dnsPatch, contains('r.group.Reset()'));
      expect(dnsPatch, contains('newNetworkDNSClient('));
    });
  });

  group('Batch 11 regression guards & open patch audit (STAB-052 ~ STAB-055)', () {
    test('STAB-052: NetworkObserver is a process-lifetime singleton that never wipes system DNS on service/UI detach', () {
      expect(
        File('android/service/src/main/java/com/follow/clash/service/RemoteService.kt').existsSync(),
        isFalse,
      );
      expect(
        File('android/service/src/main/java/com/follow/clash/service/modules/NetworkObserveModule.kt').existsSync(),
        isFalse,
      );

      final netObsKt = _read('android/service/src/main/java/com/follow/clash/service/NetworkObserver.kt');
      final controllerKt = _read('android/service/src/main/java/com/follow/clash/service/VpnController.kt');
      final vpnKt = _read('android/service/src/main/java/com/follow/clash/service/VpnService.kt');
      final commonKt = _read('android/service/src/main/java/com/follow/clash/service/CommonService.kt');

      expect(netObsKt, contains('object NetworkObserver'));
      expect(netObsKt, contains('fun ensureStarted(context: Context)'));
      expect(netObsKt, isNot(contains('dnsUpdates.deactivate()')));

      final initBlock = _slice(controllerKt, 'fun ensureInitialized(', 'private fun onPhysicalNetworkHandover(');
      expect(initBlock, contains('NetworkObserver.ensureStarted(app)'));

      final loaderBlock = _slice(vpnKt, 'private val loader = moduleLoader {', 'private var startupFailure');
      expect(loaderBlock, contains('install(NotificationModule(self))'));
      expect(loaderBlock, contains('install(SuspendModule(self))'));
      expect(loaderBlock, isNot(contains('NetworkObserveModule')));
      expect(vpnKt, isNot(contains('Core.updateDNS')));
      expect(commonKt, isNot(contains('Core.updateDNS')));
    });

    test('STAB-053: NetworkObserver uses registerBestMatchingNetworkCallback, masks IFA_F_TEMPORARY IPv6 prefixes, and drives UnderlyingNetworkMode', () {
      final netObsKt = _read('android/service/src/main/java/com/follow/clash/service/NetworkObserver.kt');
      final vpnKt = _read('android/service/src/main/java/com/follow/clash/service/VpnService.kt');

      final regBlock = _slice(netObsKt, 'private fun registerCallbacks(', 'fun addPhysicalListener(');
      expect(regBlock, contains('manager.registerBestMatchingNetworkCallback(defaultRequest, defaultCallback, observerHandler)'));

      final addrBlock = _slice(netObsKt, 'internal fun normalizeDialableAddress(', 'private class ObservedNetworkState');
      expect(addrBlock, contains('if (isTemporary && address is Inet6Address)'));
      expect(addrBlock, contains(r'"$it/$prefix"'));
      expect(addrBlock, contains('OsConstants.IFA_F_TEMPORARY'));

      expect(netObsKt, contains('sealed interface UnderlyingNetworkMode'));
      expect(netObsKt, contains('data class Explicit(val network: Network)'));
      expect(netObsKt, contains('data object FollowSystemDefault'));
      expect(netObsKt, contains('data object Offline'));

      final underBlock = _slice(vpnKt, 'fun applyUnderlyingNetworkMode(', 'override fun onLowMemory()');
      expect(underBlock, contains('setUnderlyingNetworks(mode.toNetworkArray())'));
    });

    test('STAB-054: core/dns_handover.go clears cache and resets connections on handover, and VpnController handover recovery is unconditional', () {
      final dnsHandoverGo = _read('core/dns_handover.go');
      final controllerKt = _read('android/service/src/main/java/com/follow/clash/service/VpnController.kt');

      expect(dnsHandoverGo, contains('if networkChanged {'));
      expect(dnsHandoverGo, contains('if networkChanged || value != nil {'));
      expect(dnsHandoverGo, isNot(contains('} else if value != nil {')));

      final clearBlock = dnsHandoverGo.substring(dnsHandoverGo.indexOf('if networkChanged || value != nil {'));
      expect(clearBlock, contains('r.ClearCache()'));
      expect(clearBlock, isNot(contains('\t\tresolver.ClearCache()')));
      expect(clearBlock, contains('resolver.ResetConnection()'));

      final handoverBlock = _slice(controllerKt, 'private fun onPhysicalNetworkHandover(', 'fun onServiceCreated(');
      expect(handoverBlock, contains('closeConnections = true'));
      expect(handoverBlock, isNot(contains('config.closeConnections')));
      expect(handoverBlock, contains('coreLifecycleAction("resetConnections")'));
      expect(handoverBlock, contains('coreLifecycleAction("closeConnections")'));
    });

    test('STAB-055: handover patches omit WireGuard/H2/MASQUE, retire pools lazily without closing half-open streams, hold mutex across create(), and return bare ErrChanged', () {
      final protoPatch = _read('core/patches/mihomo/protocol-network-handover.patch');
      final anytlsPatch = _read('core/patches/mihomo/anytls-network-handover.patch');
      final dialPatch = _read('core/patches/mihomo/dial-budget.patch');

      // 1) WireGuard, HTTP/2 vmess transport, and MASQUE are not patched for network generation handover.
      expect(protoPatch, isNot(contains('adapter/outbound/wireguard.go')));
      expect(protoPatch, isNot(contains('transport/vmess/h2.go')));
      expect(protoPatch, isNot(contains('adapter/outbound/masque.go')));

      // 2) networkpath.Pool keeps retired clients alive indefinitely while refs > 0 and calls p.create() under p.mu.Lock().
      final acqBlock = _slice(protoPatch, 'func (p *Pool[T]) acquire()', 'func (p *Pool[T]) release(');
      expect(acqBlock, contains('p.mu.Lock()'));
      expect(acqBlock, contains('if old.refs == 0 {'));
      expect(acqBlock, contains('value, err := p.create()'));

      // 3) anytls CreateStream returns errNetworkChanged without a single retry on the new epoch.
      expect(anytlsPatch, contains('if epoch != networkEpoch.Load() {\n+\t\tsession.Close()\n+\t\treturn nil, errNetworkChanged'));

      // 4) dial-budget.patch still passes context.Background() into resolveMetadata for handleUDPConn and handleTCPConn.
      expect(dialPatch, contains('+\t\t\tproxy, rule, err := resolveMetadata(context.Background(), metadata)'));
      expect(dialPatch, contains('+\tproxy, rule, err := resolveMetadata(context.Background(), metadata)'));
    });
  });
}
