import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'error.dart';

final _log = Logger('mihomo_patcher');

class MihomoPatcher {
  final String rootDir;

  MihomoPatcher({required this.rootDir});

  String get _mihomoPath => p.join(rootDir, 'core', 'Clash.Meta');
  void apply() {
    if (!Directory(_mihomoPath).existsSync()) {
      throw BuildException('Mihomo submodule not found: $_mihomoPath');
    }
    const names = <String>[
      'proxy-only-traffic.patch',
      'vpn-runtime-hooks.patch',
      'anytls-network-handover.patch',
      'protocol-network-handover.patch',
      'dial-budget.patch',
      'dns-network-handover.patch',
      'mixed-listener-startup.patch',
      'provider-commit-guard.patch',
      'https-redirect-guard.patch',
      'provider-observation.patch',
      'rule-snapshot.patch',
      'fake-ip-pool-scope.patch',
      'ntp-ownership.patch',
      'legacy-bind.patch',
      'embedded-controller.patch',
      'atomic-access.patch',
      'atomic-resolver.patch',
      'profile-trust.patch',
      'plugin-trust.patch',
      'dns-trust.patch',
      'provider-identity.patch',
      'relay-trust.patch',
      'udp-payload.patch',
      'udp-inbound-address.patch',
      'group-selection.patch',
    ];

    // Later patches can change lines introduced by earlier ones. Check the
    // ordered series together so git can unwind overlapping hunks in memory.
    // A partial or incompatible checkout still goes through individual checks.
    final files = [
      for (final name in names)
        File(p.join(rootDir, 'core', 'patches', 'mihomo', name)),
    ];
    for (final file in files) {
      if (!file.existsSync()) {
        throw BuildException('Required Mihomo patch not found: ${file.path}');
      }
    }
    final prefix = _appliedPrefix(files);
    if (prefix > 0) _log.info('Verified $prefix applied Mihomo patches.');
    for (final file in files.skip(prefix)) {
      _applyPatch(file.path);
    }
  }

  int _appliedPrefix(List<File> files) {
    final temp = Directory.systemTemp.createTempSync('mihomo-check-');
    try {
      final series = File(p.join(temp.path, 'series.patch'));
      for (var count = files.length; count > 0; count--) {
        if (!_gitApplyCheck(files[count - 1].path, reverse: true)) continue;
        series.writeAsBytesSync([
          for (final file in files.take(count)) ...[
            ...file.readAsBytesSync(),
            10
          ],
        ]);
        if (_gitApplyCheck(series.path, reverse: true)) return count;
      }
      return 0;
    } finally {
      temp.deleteSync(recursive: true);
    }
  }

  void _applyPatch(String path) {
    final name = p.basename(path);
    if (_gitApplyCheck(path, reverse: true)) {
      _log.info('Mihomo patch $name is already applied.');
      return;
    }
    if (!_gitApplyCheck(path)) {
      throw BuildException(
        'Mihomo patch $name is incompatible with this core revision. '
        'Rebase core/patches/mihomo/$name before '
        'building or releasing.',
      );
    }

    final result = Process.runSync(
      'git',
      ['apply', '--whitespace=nowarn', path],
      workingDirectory: _mihomoPath,
      stdoutEncoding: systemEncoding,
      stderrEncoding: systemEncoding,
    );
    if (result.exitCode != 0) {
      throw CommandFailedException(
        executable: 'git',
        arguments: ['apply', '--whitespace=nowarn', path],
        exitCode: result.exitCode,
        stdout: (result.stdout as String).trim(),
        stderr: (result.stderr as String).trim(),
      );
    }
    _log.info('Applied Mihomo patch $name.');
  }

  bool _gitApplyCheck(String path, {bool reverse = false}) {
    final arguments = [
      'apply',
      if (reverse) '--reverse',
      '--check',
      path,
    ];
    final result = Process.runSync(
      'git',
      arguments,
      workingDirectory: _mihomoPath,
      stdoutEncoding: systemEncoding,
      stderrEncoding: systemEncoding,
    );
    if (result.exitCode != 0 && !reverse) {
      _log.severe(
          'git apply --check failed: ${(result.stderr as String).trim()}');
    }
    return result.exitCode == 0;
  }
}
