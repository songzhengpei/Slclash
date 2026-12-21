/// Keep the readback safe even across an older Android service rebind. No
/// addresses, package names, exclusion lists or free-form errors cross here.
Map<String, dynamic>? decodeVpnReadback(
  Object? value, {
  required int sessionId,
  required String state,
  required bool permissionMissing,
}) {
  if (state == 'STOPPED') {
    if (permissionMissing) return const {'failure': 'permission'};
    if (value case {
      'failure': 'establish' || 'revoked' || 'listener' || 'tun',
    }) {
      return {'failure': (value as Map)['failure']};
    }
    return null;
  }
  if (state != 'RUNNING' || sessionId <= 0 || value is! Map) return null;
  if (value['enable'] is! bool) return null;
  final result = _readFields(value);
  final receipt = value['receipt'];
  if (receipt is Map &&
      receipt['sessionId'] == sessionId &&
      establishedVpn(receipt)) {
    result['receipt'] = Map<String, dynamic>.unmodifiable({
      ..._readFields(receipt),
      'instance': receipt['instance'],
      'sessionId': sessionId,
      'established': true,
      'tunStarted': true,
      if (const {
        'off',
        'unsupported',
        'attached',
        'associated',
        'unverified',
      }.contains(receipt['proxy']))
        'proxy': receipt['proxy'],
      for (final key in ['appsSkipped', 'appsAccepted'])
        if (receipt[key] case final int count when count >= 0) key: count,
    });
  }
  return Map.unmodifiable(result);
}

bool establishedVpn(Object? receipt) =>
    receipt is Map &&
    receipt['instance'] is int &&
    receipt['instance'] > 0 &&
    receipt['enable'] == true &&
    receipt['established'] == true &&
    receipt['tunStarted'] == true;

Map<String, dynamic> _readFields(Map source) => {
  for (final key in [
    'enable',
    'systemProxyRequested',
    'accessControl',
    'allowBypass',
    'ipv6',
  ])
    if (source[key] is bool) key: source[key],
  for (final key in ['routeCount', 'mtu', 'dnsServerCount', 'port'])
    if (source[key] case final int number when number >= 0) key: number,
  if (const {'mixed', 'system', 'mips', 'gvisor'}.contains(source['stack']))
    'stack': source['stack'],
  if (const {'all', 'allow', 'exclude'}.contains(source['accessMode']))
    'accessMode': source['accessMode'],
};
