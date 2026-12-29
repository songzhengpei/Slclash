import 'dart:convert';
import 'package:fl_clash/services/home_network_config.dart';
import 'package:fl_clash/services/agent/agent_redaction.dart';
import 'package:fl_clash/views/config/authentication_mask.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const scope = '71:abababababababababababababababab';
  const config = HomeNetworkConfig(
    targets: ['192.168.50.0/24', '100.101.102.103', 'nas.family.ts.net'],
    scopes: [scope],
    probeHost: '192.168.50.1',
    probePort: 8443,
  );
  final enabled = config.copyWith(enabled: true);
  test('Wi-Fi stays device-local and is not a second target list', () {
    const wifi = (ssid: 'Home', gateway: '192.168.50.1', prefix: 24);
    final data = enabled.copyWith(homeWifi: wifi).toJson();
    final restored = HomeNetworkConfig.fromJson(data);
    expect(restored.homeWifi, wifi);
    expect(restored.copyWith(allowSubnets: false).homeWifi, wifi);
    expect(restored.copyWith(clearWifi: true).toJson(), enabled.toJson());
    expect(HomeNetworkConfig.fromJson(enabled.toJson()).homeWifi, isNull);
    expect(
      bindHomeNetwork('x', scope, data),
      bindHomeNetwork('x', scope, enabled.toJson()),
    );
  });
  const yaml = 'mode: "rule"\nipv6: false\nmixed-port: 7891\n';
  final saved = {
    ...enabled.toJson(),
    'revision': 'abababababababababababababababab',
  };
  test(
    'default off, draft can be incomplete, activation needs an owner but no target or probe',
    () {
      expect(const HomeNetworkConfig().enabled, isFalse);
      expect(homeNetworkValidation(const HomeNetworkConfig()), isNull);
      expect(homeNetworkValidation(enabled), isNull);
      expect(homeNetworkValidation(enabled.copyWith(scopes: [])), 'scopes');
      expect(
        homeNetworkValidation(enabled.copyWith(probeHost: '192.168.51.1')),
        'probe',
      );
      expect(
        homeNetworkValidation(enabled.copyWith(hostname: 'x.y')),
        'hostname',
      );
      expect(homeNetworkValidation(enabled.copyWith(targets: [])), 'probe');
      expect(
        homeNetworkValidation(enabled.copyWith(targets: [], probeHost: '')),
        isNull,
      );
      final restricted = enabled.copyWith(allowSubnets: false);
      expect(restricted.probeEnabled, isFalse);
      expect(restricted.activeTargets, [
        '100.101.102.103',
        'nas.family.ts.net',
      ]);
      final bound = bindHomeNetwork(yaml, scope, {
        ...saved,
        'allowSubnets': false,
      });
      expect(homeRouteAddresses(['1.0.0.0/8'], bound), [
        '1.0.0.0/8',
        '100.101.102.103/32',
      ]);
      expect(
        HomeNetworkConfig.fromJson(
          {...saved}..remove('allowSubnets'),
        ).allowSubnets,
        isTrue,
      );
      expect(HomeNetworkConfig.fromJson(saved).toJson(), enabled.toJson());
    },
  );
  test('all profiles follows additions, old selections stay restricted', () {
    const another = '72:abababababababababababababababab';
    final initial = HomeNetworkConfig.forDevice(null, [scope]);
    expect(initial.enabled, isFalse);
    expect(initial.allProfiles, isTrue);
    final all = {...saved, 'allProfiles': true};
    expect(HomeNetworkConfig.forDevice(all, [scope, another]).scopes, [
      scope,
      another,
    ]);
    expect(bindHomeNetwork(yaml, another, all), endsWith(yaml));
    expect(bindHomeNetwork(yaml, another, all), isNot(yaml));
    expect(bindHomeNetwork(yaml, null, all), same(yaml));
    final old = {...saved}
      ..remove('allProfiles')
      ..remove('autoTargets');
    final restored = HomeNetworkConfig.forDevice(old, [scope, another]);
    expect(restored.scopes, [scope]);
    expect(restored.autoTargets, isFalse);
    expect(bindHomeNetwork(yaml, another, old), same(yaml));
  });

  test('only selected private, tailnet and named MagicDNS destinations', () {
    for (final s in [
      '100.64.0.1',
      '192.168.0.0/16',
      '172.31.255.255',
      '10.12.0.0/16',
      'fd7a:115c:a1e0::7',
      'pc.home.ts.net',
    ]) {
      expect(validHomeTarget(s), isTrue, reason: s);
    }
    for (final s in [
      '100.128.0.1',
      '192.168.0.0/15',
      '10.0.1.1/24',
      '10.0.0.0/7',
      '0.0.0.0/0',
      '::/0',
      '192.168.0.1/1',
      '127.0.0.1',
      '8.8.8.8',
      'foo.ts.net',
      'invalid.@.ts.net',
      'host.site.ts.net/path',
      'localhost',
      '',
    ]) {
      expect(validHomeTarget(s), isFalse, reason: s);
    }
    expect(validHomeProbe('NAS.family.ts.net', 443, config.targets), isTrue);
    expect(validHomeProbe('192.168.50.254', 65535, config.targets), isTrue);
    expect(validHomeProbe('192.168.50.254', 0, config.targets), isFalse);
    expect(validHomeProbe('192.168.50.254', 65536, config.targets), isFalse);
    expect(validHomeProbe('192.168.50.0/24', 80, config.targets), isFalse);
    expect(
      validHomeProbe('camera.family.ts.net', 443, config.targets),
      isFalse,
    );
  });
  test(
    'source replacement, disabled, and unrelated profiles are byte-identical',
    () {
      for (final s in [
        null,
        '71:different',
        '72:abababababababababababababababab',
      ]) {
        expect(bindHomeNetwork(yaml, s, saved), same(yaml));
      }
      expect(bindHomeNetwork(yaml, scope, null), same(yaml));
      expect(bindHomeNetwork(yaml, scope, config.toJson()), same(yaml));
      final bound = bindHomeNetwork(yaml, scope, saved);
      expect(bound, endsWith(yaml));
      expect(runtimeMixedPort(bound), 7891);
      expect(runtimeIpv6(bound), false);
      expect(homeRouteAddresses([], bound), isEmpty);
      expect(homeRouteAddresses(['0.0.0.0/0'], bound), ['0.0.0.0/0']);
      const routes = ['96.0.0.0/4', '::/0'];
      expect(homeRouteAddresses(routes, bound), [...routes, '192.168.50.0/24']);
      expect(homeRouteAddresses(routes, yaml), same(routes));
      expect(homeRouteAddresses(['1.0.0.0/8'], bound), [
        '1.0.0.0/8',
        '192.168.50.0/24',
        '100.101.102.103/32',
      ]);
      expect(jsonEncode(saved), isNot(contains('auth-key')));
    },
  );
  test('YAML and agent outputs mask user supplied Tailscale keys', () {
    const raw = 'proxies: [{name: Home, type: tailscale, auth-key: dummy-key}]';
    final masked = maskAuthenticationYaml(raw);
    expect(masked, isNot(contains('dummy-key')));
    expect(restoreAuthenticationYaml(masked, raw), contains('dummy-key'));
    expect(
      jsonEncode(
        redactConfigValue('proxies', [
          {'auth-key': 'dummy-key'},
        ]),
      ),
      isNot(contains('dummy-key')),
    );
  });

  test(
    'dialerProxies normalizes, persists per scope, and stays backwards-compatible',
    () {
      const otherScope = '72:cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd';
      expect(const HomeNetworkConfig().dialerProxies, isEmpty);
      expect(const HomeNetworkConfig().dialerProxyFor(scope), isEmpty);
      expect(const HomeNetworkConfig().dialerProxyFor(null), isEmpty);

      final legacy = {...saved}..remove('dialerProxies');
      expect(HomeNetworkConfig.fromJson(legacy).dialerProxies, isEmpty);

      final updated = enabled
          .withDialerProxy(scope, '  ProxyGroup  ')
          .withDialerProxy(otherScope, 'Relay');
      expect(updated.dialerProxyFor(scope), 'ProxyGroup');
      expect(updated.dialerProxyFor(otherScope), 'Relay');

      final restored = HomeNetworkConfig.fromJson(updated.toJson());
      expect(restored.dialerProxies, {
        scope: 'ProxyGroup',
        otherScope: 'Relay',
      });

      for (final cleared in [
        '',
        '   ',
        'DIRECT',
        'direct',
        'REJECT',
        'reject-drop',
        'PASS',
        'sl-home-relay',
        'SL-HOME-auto',
      ]) {
        final next = updated.withDialerProxy(scope, cleared);
        expect(next.dialerProxyFor(scope), isEmpty, reason: cleared);
        expect(next.dialerProxyFor(otherScope), 'Relay', reason: cleared);
      }

      final dirty = HomeNetworkConfig.fromJson({
        ...saved,
        'dialerProxies': {
          ' $scope ': '  ProxyGroup  ',
          '': 'Relay',
          '73:1111': '',
          '74:2222': 'direct',
          '75:3333': 'REJECT',
          '76:4444': 'REJECT-DROP',
          '77:5555': 'pass',
          '78:6666': 'sl-home-self',
        },
      });
      expect(dirty.dialerProxies, {scope: 'ProxyGroup'});
    },
  );

  test(
    'bindHomeNetwork emits dialerProxy only for matching scope and omits direct',
    () {
      Map<String, dynamic> decodeHeader(String bound) {
        final firstLine = bound.split('\n').first;
        const prefix = '# slclash-home-v1 ';
        expect(firstLine, startsWith(prefix));
        return jsonDecode(
              utf8.decode(base64Url.decode(firstLine.substring(prefix.length))),
            )
            as Map<String, dynamic>;
      }

      const otherScope = '72:cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd';
      final directMeta = decodeHeader(bindHomeNetwork(yaml, scope, saved));
      expect(directMeta.containsKey('dialerProxy'), isFalse);

      final withProxy = {
        ...enabled.withDialerProxy(scope, 'ProxyGroup').toJson(),
        'revision': saved['revision'],
        'allProfiles': true,
      };
      final proxyMeta = decodeHeader(bindHomeNetwork(yaml, scope, withProxy));
      expect(proxyMeta['dialerProxy'], 'ProxyGroup');

      final otherMeta = decodeHeader(
        bindHomeNetwork(yaml, otherScope, withProxy),
      );
      expect(otherMeta.containsKey('dialerProxy'), isFalse);

      final builtinMeta = decodeHeader(
        bindHomeNetwork(yaml, scope, {
          ...saved,
          'dialerProxies': {scope: 'DIRECT'},
        }),
      );
      expect(builtinMeta.containsKey('dialerProxy'), isFalse);
    },
  );

  test('homeNetworkValidation rejects invalid dialerProxy values', () {
    expect(
      homeNetworkValidation(
        enabled.copyWith(dialerProxies: {scope: 'ProxyGroup'}),
      ),
      isNull,
    );
    expect(
      homeNetworkValidation(
        enabled.copyWith(dialerProxies: {scope: 'a' * 256}),
      ),
      isNull,
    );
    for (final bad in [
      'sl-home-relay',
      'SL-HOME-relay',
      'Proxy\nLine',
      'Proxy\rLine',
      'Proxy\x00Null',
      'a' * 257,
    ]) {
      expect(
        homeNetworkValidation(enabled.copyWith(dialerProxies: {scope: bad})),
        'dialerProxy',
        reason: bad,
      );
    }
  });

  test('allowDevices persists, appends tailnet CIDRs in exact order, and updates probe/routes', () {
    expect(const HomeNetworkConfig().allowDevices, isFalse);
    final legacy = {...saved}..remove('allowDevices');
    expect(HomeNetworkConfig.fromJson(legacy).allowDevices, isFalse);

    final withDevices = enabled.copyWith(allowDevices: true);
    expect(HomeNetworkConfig.fromJson(withDevices.toJson()).allowDevices, isTrue);
    expect(withDevices.activeTargets, [
      '192.168.50.0/24',
      '100.101.102.103',
      'nas.family.ts.net',
      '100.64.0.0/10',
      'fd7a:115c:a1e0::/48',
    ]);

    final devicesOnly = withDevices.copyWith(allowSubnets: false);
    expect(devicesOnly.activeTargets, [
      '100.101.102.103',
      'nas.family.ts.net',
      '100.64.0.0/10',
      'fd7a:115c:a1e0::/48',
    ]);

    final dedup = enabled.copyWith(
      targets: ['100.64.0.0/10', '192.168.50.0/24'],
      allowDevices: true,
    );
    expect(dedup.activeTargets, [
      '100.64.0.0/10',
      '192.168.50.0/24',
      'fd7a:115c:a1e0::/48',
    ]);

    const tailnetProbe = HomeNetworkConfig(
      enabled: true,
      allowDevices: true,
      scopes: [scope],
      probeHost: '100.64.0.2',
      probePort: 443,
    );
    expect(homeNetworkValidation(tailnetProbe), isNull);
    expect(tailnetProbe.probeEnabled, isTrue);
    expect(
      homeNetworkValidation(tailnetProbe.copyWith(allowDevices: false)),
      'probe',
    );
    expect(
      homeNetworkValidation(
        tailnetProbe.copyWith(probeHost: 'fd7a:115c:a1e0::2'),
      ),
      isNull,
    );

    final bound = bindHomeNetwork(yaml, scope, {
      ...tailnetProbe.toJson(),
      'revision': saved['revision'],
    });
    expect(homeRouteAddresses(['1.0.0.0/8'], bound), [
      '1.0.0.0/8',
      '100.64.0.0/10',
    ]);
    expect(homeRouteAddresses(['1.0.0.0/8', '2000::/3'], bound), [
      '1.0.0.0/8',
      '2000::/3',
      '100.64.0.0/10',
      'fd7a:115c:a1e0::/48',
    ]);
    expect(homeRouteAddresses(['1.0.0.0/8', '::/0'], bound), [
      '1.0.0.0/8',
      '::/0',
      '100.64.0.0/10',
    ]);
  });

  test('isTailscaleIp, device info, and HomePingResult parse defensively', () {
    expect(isTailscaleIp('100.64.0.1'), isTrue);
    expect(isTailscaleIp('100.127.255.254'), isTrue);
    expect(isTailscaleIp('fd7a:115c:a1e0::1'), isTrue);
    for (final bad in [
      '',
      '100.64.0.0/10',
      'fd7a:115c:a1e0::/48',
      '192.168.50.1',
      '8.8.8.8',
      'nas.family.ts.net',
    ]) {
      expect(isTailscaleIp(bad), isFalse, reason: bad);
    }

    final self = HomeSelfInfo.fromJson({
      'name': 'phone',
      'ips': ['100.64.0.1', '8.8.8.8', '100.64.0.0/10'],
      'online': true,
    });
    expect(self, isNotNull);
    expect(self!.primaryIp, '100.64.0.1');
    expect(self.ips, ['100.64.0.1']);
    expect(HomeSelfInfo.fromJson('bad'), isNull);
    expect(HomeSelfInfo.fromJson({'name': '', 'ips': []}), isNull);

    final peer = HomePeerInfo.fromJson({
      'id': 'peer-1',
      'name': 'nas',
      'os': 'linux',
      'ips': ['100.64.0.2', '8.8.8.8'],
      'online': true,
      'active': true,
      'direct': false,
      'relay': 'sin',
      'lastSeen': 1700000000000,
      'routes': ['192.168.50.0/24', '0.0.0.0/0'],
    });
    expect(peer, isNotNull);
    expect(peer!.primaryIp, '100.64.0.2');
    expect(peer.routes, ['192.168.50.0/24']);
    expect(peer.relay, 'sin');
    expect(peer.lastSeenMs, 1700000000000);
    expect(HomePeerInfo.fromJson({'id': '', 'name': ''}), isNull);

    final direct = parseHomePingResult(
      jsonEncode({'ok': true, 'path': 'direct', 'latencyMs': 18}),
    );
    expect(direct.ok, isTrue);
    expect(direct.path, 'direct');
    expect(direct.latencyMs, 18);

    final derp = parseHomePingResult(
      jsonEncode({'ok': true, 'path': 'derp', 'via': 'sin', 'latencyMs': 142.4}),
    );
    expect(derp.ok, isTrue);
    expect(derp.path, 'derp');
    expect(derp.via, 'sin');
    expect(derp.latencyMs, 142);

    final timeout = parseHomePingResult(
      jsonEncode({'ok': false, 'error': 'timeout'}),
    );
    expect(timeout.ok, isFalse);
    expect(timeout.error, 'timeout');

    expect(parseHomePingResult('unavailable').error, 'unavailable');
    expect(parseHomePingResult('{broken').error, 'invalid');
    expect(const HomePingResult.failure('busy').error, 'busy');
  });
}
