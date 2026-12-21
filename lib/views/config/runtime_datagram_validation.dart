part of 'runtime_field_spec.dart';

const _hy2ObfsFields = {
  'obfs-password',
  'obfs-min-packet-size',
  'obfs-max-packet-size',
};

dynamic _decoded(Map row, String key) => row[decoderKey(row, key).key];

// This only controls suggestions. Inherited and unknown values remain editable.
bool _datagramFieldAvailable(Map row, String key, {required bool listener}) {
  switch (row['type']) {
    case 'hysteria2':
      final mode = _decoded(row, 'obfs');
      if (key == 'obfs-password') {
        return mode == 'gecko' || mode == 'salamander';
      }
      if (_hy2ObfsFields.contains(key)) return mode == 'gecko';
      if (!listener && key == 'hop-interval') {
        return _filled(_decoded(row, 'ports'));
      }
    case 'tuic':
      if (key == 'bbr-profile') {
        final cc =
            _decoded(row, 'congestion-controller') ?? (listener ? 'bbr' : '');
        return cc == 'bbr' || cc == 'bbr_meta_v2';
      }
      if (!listener && key == 'udp-over-stream-version') {
        return _enabled(_decoded(row, 'udp-over-stream'));
      }
      if (!listener && key == 'request-timeout') {
        return _transportPresent(_decoded(row, 'token'));
      }
  }
  return true;
}

ProtocolIssue? _validateDatagram(Map row, {required bool listener}) {
  ProtocolIssue issue(
    String field, [
    ProtocolProblem problem = ProtocolProblem.invalid,
  ]) => (field: field, problem: problem);
  dynamic read(String key) => _decoded(row, key);
  switch (row['type']) {
    case 'hysteria2':
      final mode = read('obfs');
      if (_transportPresent(mode)) {
        if (!_hy2Obfs.contains(mode)) return issue('obfs');
        if (!_transportPresent(read('obfs-password'))) {
          return issue('obfs-password', ProtocolProblem.missing);
        }
        if (mode == 'gecko') {
          final a = _transportInt(read('obfs-min-packet-size')),
              b = _transportInt(read('obfs-max-packet-size'));
          if (a == null || a < 0 || a > 2048) {
            return issue('obfs-min-packet-size');
          }
          if (b == null ||
              b < 0 ||
              b > 2048 ||
              (b == 0 ? 1200 : b) < (a == 0 ? 512 : a)) {
            return issue('obfs-max-packet-size');
          }
        }
      }
      final hopping = !listener && _filled(read('ports'));
      final realm = read('realm-opts');
      if (realm != null && realm is! Map) return issue('realm-opts');
      if (realm is Map && _enabled(_decoded(realm, 'enable'))) {
        if (hopping) {
          return issue('ports / realm-opts', ProtocolProblem.conflict);
        }
        for (final name in [
          'server-url',
          if (listener) ...['realm-id', 'stun-servers'],
        ]) {
          final v = _decoded(realm, name);
          if (!_filled(v)) {
            return issue('realm-opts.$name', ProtocolProblem.missing);
          }
          if (name == 'stun-servers' &&
              (v is! List || v.any((s) => !_filled(s)))) {
            return issue('realm-opts.$name');
          }
        }
      }
      if (hopping && _transportPresent(read('hop-interval'))) {
        final interval = read('hop-interval').toString();
        if (interval.contains(RegExp('[,/]')) ||
            !validRuntimeRanges(interval, min: 0, max: 9223372036)) {
          return issue('hop-interval');
        }
      }
    case 'mieru':
      if (listener) {
        final idle = _transportInt(read('tcp-idle-timeout'));
        if (idle == null || idle != 0 && idle < 60) {
          return issue('tcp-idle-timeout');
        }
      } else {
        for (final (key, choices) in [
          ('handshake-mode', _mieruHandshake),
          ('multiplexing', _mieruMultiplexing),
        ]) {
          if (_transportPresent(read(key)) && !choices.contains(read(key))) {
            return issue(key);
          }
        }
      }
    case 'tuic':
      final key = tuicAuthIssue(row, listener: listener, editing: true);
      if (key != null) {
        return issue(key, switch (key) {
          'token / uuid' => ProtocolProblem.conflict,
          'token / uuid + password' => ProtocolProblem.alternative,
          _ => ProtocolProblem.invalid,
        });
      }
      // NewTuic validates this option even when UDP over stream is off.
      if (!listener &&
          !const {
            0,
            1,
            2,
          }.contains(_transportInt(read('udp-over-stream-version')))) {
        return issue('udp-over-stream-version');
      }
  }
  return null;
}
