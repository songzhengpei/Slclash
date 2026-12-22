import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/services/mihomo_config/runtime_config_commit.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/services/settings/settings_commit.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const base = Config(currentProfileId: 1, themeProps: defaultThemeProps);
final changed = base.copyWith.patchClashConfig(mode: Mode.global);

String document(String group, {String mode = 'rule'}) => yaml.encode({
  'mode': mode,
  'proxy-groups': [
    {
      'name': group,
      'type': 'select',
      'proxies': ['DIRECT'],
    },
  ],
  'rules': ['MATCH,$group'],
});

SettingsFence stamp({
  String revision = 'r0',
  int id = 1,
  String epoch = 'e0',
  String state = 'RUNNING',
  String? listenerFailureRevision,
}) => SettingsFence(
  sessionId: id,
  state: state,
  epoch: epoch,
  configRevision: revision,
  listenerFailureRevision: listenerFailureRevision,
);

class _Service extends Fake implements Service {
  _Service(this.file);
  final File file;
  SettingsFence? current = stamp();
  final calls = <String>[];
  final vpnIpv6 = <bool>[];
  String runtime = document('A');
  Future<void> Function(String operation)? beforeReturn;
  bool lostReply = false;
  bool failSync = false;
  bool failReconfigure = false;
  String? pending;
  String? rejectStage;
  String? rollback;
  String? stableAtPrepare;
  bool degraded = false;

  @override
  Future<SettingsFence?> freshSettingsFence() async => current;

  @override
  Future<SettingsWriteResult> conditionalSettingsWrite(
    SettingsFence expected,
    String operation,
    String data, {
    String? stagedName,
    String? expectedSha256,
    String? currentSha256,
    int? profileId,
    String? profileOwner,
    String? setupData,
  }) async {
    calls.add(operation);
    const rejected = SettingsWriteResult(message: 'unconfirmed');
    if (current != expected) return rejected;
    var result = '';
    final count = calls.length;
    if (stagedName != null) {
      expect(stagedName, matches(r'^\.settings-[0-9a-f]{32}\.yaml$'));
      final staged = File(p.join(file.parent.path, stagedName));
      final bytes = await staged.readAsBytes();
      expect(sha256.convert(bytes).toString(), expectedSha256);
      expect(profileId, 1);
      expect(profileOwner, 'owner');
      expect(setupData, '{}');
      final stable = await file.readAsString();
      if (currentSha256 != null &&
          (currentSha256 !=
                  sha256.convert(utf8.encode(pending ?? stable)).toString() ||
              (pending != null && stableAtPrepare != stable))) {
        return rejected;
      }
      current = stamp(revision: 'r$count', epoch: expected.epoch);
      if (rejectStage != null) {
        return SettingsWriteResult(
          fence: current,
          message: 'candidate rejected',
          stage: rejectStage,
          rollback: rollback,
        );
      }
      pending = utf8.decode(bytes);
      stableAtPrepare = stable;
      if (operation == 'updateConfig') {
        expect(jsonDecode(data), {'mode': 'global'});
        runtime = document('A', mode: 'global');
      } else {
        runtime = utf8.decode(bytes);
      }
    } else if (operation == 'profileFallback') {
      if (profileOwner != 'owner' || profileId != 1) return rejected;
      current = stamp(revision: 'restored', state: 'STOPPED');
    } else if (operation == 'reconfigure') {
      vpnIpv6.add(jsonDecode(data)['ipv6'] as bool);
      current = stamp(revision: expected.configRevision, epoch: 'e$count');
      if (failReconfigure) {
        failReconfigure = false;
        result = 'reconfigure failed';
      }
    } else if (operation == 'sync') {
      if (failSync) {
        failSync = false;
        result = 'failed';
      } else {
        if (!degraded) await file.writeAsString(pending!);
        pending = null;
      }
    }
    final receipt = current;
    await beforeReturn?.call(operation);
    return lostReply
        ? rejected
        : SettingsWriteResult(
            message: result,
            degraded: degraded,
            fence: receipt,
            stage: stagedName != null || operation == 'profileFallback'
                ? 'applied'
                : null,
          );
  }
}

void main() {
  late Directory directory;
  late File file;
  late _Service channel;
  late SettingsRuntimeRecord baseline;
  SettingsRuntimeRecord? confirmed;
  var invalidated = false;
  var baselineInvalidated = false;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('settings-commit-');
    file = File(p.join(directory.path, 'config.yaml'));
    channel = _Service(file);
    await file.writeAsString(channel.runtime);
    baseline = SettingsRuntimeRecord(
      base,
      channel.runtime,
      configRevision: 'r0',
      profileOwner: 'owner',
    );
    confirmed = null;
    invalidated = false;
    baselineInvalidated = false;
  });
  tearDown(() async {
    expect(directory.listSync().map((entry) => entry.path), [file.path]);
    await directory.delete(recursive: true);
  });

  Future<void> apply({
    String group = 'A',
    SettingsFence? initial,
    SettingsApplyKind kind = SettingsApplyKind.hot,
    Config? candidate,
    String? materialized,
  }) => commitRunningSettings(
    channel: channel,
    initial: initial ?? stamp(),
    profileOwner: 'owner',
    previous: baselineInvalidated ? null : baseline,
    kind: kind,
    candidate: candidate ?? changed,
    materialized: materialized ?? document(group, mode: 'global'),
    configFile: file,
    setupData: '{}',
    syncData: (_) => '{}',
    active: () => true,
    invalidateDigest: () => invalidated = true,
    invalidateBaseline: () => baselineInvalidated = true,
    replacedProviders: () {},
    acknowledge: (config, text, revision) {
      confirmed = SettingsRuntimeRecord(
        config,
        text,
        configRevision: revision,
        profileOwner: 'owner',
      );
    },
  );

  bool skip(String text, SettingsFence? remote) => canSkipProfileSetup(
    record: confirmed,
    profileOwner: 'owner',
    remote: remote,
    profileId: 1,
    materialized: text,
    acknowledgedDigest: 'equal',
    digest: 'equal',
  );

  test('no subscription cannot preload, write, or reuse an empty digest', () {
    final failure = profileSetupFailure(null, '');
    expect(failure, SetupConfigOutcome.failed);
    expect(failure!.mayContinueStart, isFalse);
    expect(profileSetupFailure(1, ''), SetupConfigOutcome.failed);
    expect(profileSetupFailure(1, baseline.yaml), isNull);
    confirmed = const SettingsRuntimeRecord(base, '', configRevision: 'r0');
    expect(skip('', stamp()), isFalse);
  });

  testWidgets(
    'an edit during A to B waits for B then applies the pending mode',
    (tester) async {
      final owner = RuntimeConfigCommitOwner();
      final b = base.copyWith(currentProfileId: 2);
      final edited = b.copyWith.patchClashConfig(mode: Mode.global);
      var config = b;
      var record = baseline;
      final applied = <String>[];
      final generation = owner.beginRequest();
      final queue = SettingsApplyQueue(
        baseline: base,
        read: () => config,
        canApply: () => true,
        restorePreferences: (_) async => fail('unexpected rollback'),
        onStatus: (_) {},
        apply: (candidate, _, _) async {
          final ticket = captureSettingsGeneration(
            owner,
            record,
            candidate.currentProfileId!,
            activated: record.config.currentProfileId == 2,
          );
          await owner.commit(
            generation: ticket,
            transaction: (_) async =>
                applied.add(candidate.patchClashConfig.mode.name),
          );
        },
      );
      queue.change(base, b);
      config = edited;
      queue.change(b, config);
      await tester.pump(const Duration(seconds: 2));
      expect(applied, isEmpty);
      expect(owner.isLatest(generation), isTrue);
      await owner.commit(
        generation: generation,
        transaction: (_) async {
          applied.add('B');
          record = SettingsRuntimeRecord(b, document('B'), configRevision: 'b');
          queue.acknowledged(b);
        },
      );
      await tester.pump(const Duration(seconds: 2));
      expect(applied, ['B', 'global']);
      queue.dispose();
    },
  );

  test('same profile and cold attachment observe the pending generation', () {
    final owner = RuntimeConfigCommitOwner();
    final profile = owner.beginRequest();
    expect(
      captureSettingsGeneration(owner, baseline, 1, activated: true),
      profile,
    );
    expect(
      captureSettingsGeneration(owner, null, 1, activated: false),
      profile,
    );
    expect(
      () => captureSettingsGeneration(owner, baseline, 1, activated: false),
      throwsA(isA<SettingsApplyCancelled>()),
    );
    expect(owner.isLatest(profile), isTrue);
  });

  test('structured mode edits hot-update only the effective scalar, including local removal', () async {
    final local = base.configOverrides.setField('mode', 'rule', scope: '1:owner');
    final before = base.copyWith(configOverrides: local);
    final candidate = before.copyWith(
      configOverrides: local.clearField('mode', scope: '1:owner').setField('mode', 'global'),
    );
    expect(settingsApplyKind(base, before), SettingsApplyKind.hot);
    expect(settingsApplyKind(before, candidate), SettingsApplyKind.hot);
    expect(settingsApplyKind(candidate, base), SettingsApplyKind.hot);
    expect(settingsApplyKind(candidate, candidate.copyWith(
      configOverrides: candidate.configOverrides.setField('rules', ['MATCH,A'], scope: '1:owner'),
    )), SettingsApplyKind.reload);
    baseline = SettingsRuntimeRecord(before, channel.runtime, configRevision: 'r0', profileOwner: 'owner');
    final actual = document('A', mode: 'global');
    expect(hotSettingsDelta(baseline, candidate, actual.replaceFirst('MATCH,A', 'MATCH,B')), isNull);
    expect(hotSettingsDelta(baseline, candidate, document('A', mode: 'direct')), isNull);
    await apply(candidate: candidate, materialized: actual);
    expect(channel.calls, ['updateConfig', 'sync']);
    expect(hotSettingsDelta(confirmed!, base, document('A', mode: 'direct')), {'mode': 'direct'});
  });

  test('pure mode edit writes only the changed Go field', () async {
    await apply();
    expect(channel.calls, ['updateConfig', 'sync']);
    expect(channel.runtime, confirmed!.yaml);
    expect(await file.readAsString(), confirmed!.yaml);
    expect(skip(confirmed!.yaml, channel.current), isTrue);
    expect(skip(confirmed!.yaml, stamp(revision: 'restart')), isFalse);
    expect(skip(confirmed!.yaml, null), isFalse);
    expect(skip(document('B'), channel.current), isFalse);
  });

  test(
    'degraded B keeps A on disk and forces full reload on next edit',
    () async {
      channel.degraded = true;
      await apply(group: 'B');
      expect(channel.runtime, document('B', mode: 'global'));
      expect(await file.readAsString(), baseline.yaml);
      expect(confirmed, isNull);
      expect(baselineInvalidated, isTrue);
      expect(skip(channel.runtime, channel.current), isFalse);
      channel.degraded = false;
      await apply(initial: channel.current);
      expect(channel.calls.skip(2), ['setupConfig', 'reconfigure', 'sync']);
      expect(confirmed!.yaml, channel.runtime);
    },
  );

  test('new group and rule before delayed reload require full setup', () async {
    final reached = Completer<void>();
    final complete = Completer<void>();
    channel.beforeReturn = (op) async {
      if (op != 'setupConfig') return;
      reached.complete();
      await complete.future;
    };
    final running = apply(group: 'B');
    await reached.future;
    expect(await file.readAsString(), baseline.yaml);
    expect(invalidated, isTrue);
    expect(confirmed, isNull);
    complete.complete();
    await running;
    expect(channel.calls, ['setupConfig', 'sync']);
    expect(channel.runtime, document('B', mode: 'global'));
    expect(channel.runtime, confirmed!.yaml);
    expect(await file.readAsString(), confirmed!.yaml);
    expect(skip(channel.runtime, channel.current), isTrue);
  });

  test('later setup fences an earlier materialization', () async {
    channel.current = stamp(revision: 'profile-B');
    await expectLater(apply(), throwsA(isA<SettingsApplyCancelled>()));
    expect(channel.calls, isEmpty);
    expect(confirmed, isNull);
  });

  test('mismatched or additional changes reject the hot path', () {
    final candidate = document('A', mode: 'global');
    for (final text in [
      candidate.replaceFirst('global', 'direct'),
      '$candidate# script output\n',
      '$candidate mode: global\n',
      candidate.replaceFirst('MATCH,A', 'MATCH,B'),
    ]) {
      expect(hotSettingsDelta(baseline, changed, text), isNull);
    }
  });

  final replacements = <SettingsFence?>[
    null,
    stamp(state: 'PAUSED', epoch: 'e1'),
    stamp(epoch: 'pause-and-resume'),
    stamp(id: 2),
    stamp(revision: 'new-config'),
  ];
  for (final (index, replacement) in replacements.indexed) {
    test('changed ownership before compensation $index', () async {
      channel.failSync = true;
      channel.beforeReturn = (operation) async {
        if (operation == 'sync') channel.current = replacement;
      };
      await expectLater(apply(), throwsA(isA<SettingsApplyCancelled>()));
      expect(channel.calls, ['updateConfig', 'sync']);
      expect(confirmed, isNull);
    });
  }

  for (final stage in ['parse', 'dependencies', 'listeners']) {
    test(
      'verified $stage rejection preserves A without reapplying it',
      () async {
        channel.rejectStage = stage;
        channel.rollback = stage == 'listeners' ? 'restored' : 'none';
        await expectLater(
          apply(group: 'B'),
          throwsA(isA<SettingsApplyFailure>()),
        );
        expect(channel.calls, ['setupConfig']);
        expect(confirmed!.yaml, baseline.yaml);
        expect(confirmed!.configRevision, 'r1');
        expect(skip(document('B', mode: 'global'), channel.current), isFalse);
        expect(await file.readAsString(), baseline.yaml);
      },
    );
  }

  test('unverified rollback cannot certify either document', () async {
    channel.rejectStage = 'listeners';
    channel.rollback = 'failed';
    await expectLater(
      apply(group: 'B'),
      throwsA(isA<SettingsApplyCancelled>()),
    );
    expect(channel.calls, ['setupConfig']);
    expect(confirmed, isNull);
    expect(await file.readAsString(), baseline.yaml);
  });

  test(
    'explicit fallback is restricted to the rejected stopped receipt and source',
    () async {
      final stopped = stamp(state: 'STOPPED');
      final rejected = stamp(state: 'STOPPED', revision: 'rejected');
      channel.current = rejected;
      Future<SettingsWriteResult?> retry({
        bool current = true,
        String owner = 'owner',
        int id = 1,
        SettingsFence? start,
        String rollback = 'none',
        String stage = 'parse',
      }) => retryConfirmedProfile(
        channel: channel,
        rejected: SettingsWriteResult(
          message: 'invalid target',
          stage: stage,
          rollback: rollback,
          fence: rejected,
        ),
        initial: start ?? stopped,
        profileId: id,
        profileOwner: owner,
        mayStart: () => current,
      );
      expect(await retry(current: false), isNull);
      expect(await retry(start: stamp()), isNull);
      expect(
        await retry(
          start: stamp(state: 'STOPPED', epoch: 'different'),
        ),
        isNull,
      );
      expect(await retry(rollback: 'failed', stage: 'commit'), isNull);
      expect(
        await retry(rollback: 'failed', stage: 'dependencies', start: stamp()),
        isNull,
      );
      expect(await retry(start: rejected), isNull);
      expect(channel.calls, isEmpty);
      expect(await retry(owner: 'new-url'), isNull);
      expect(await retry(id: 2), isNull);
      expect((await retry())?.fence?.configRevision, 'restored');
      channel.current = rejected;
      expect(
        (await retry(
          rollback: 'failed',
          stage: 'dependencies',
        ))?.fence?.configRevision,
        'restored',
      );
      expect(channel.calls, List.filled(4, 'profileFallback'));
      expect(await file.readAsString(), baseline.yaml);
    },
  );

  test(
    'only a listener failure bound to this explicit startup permits replay',
    () async {
      final stopped = stamp(state: 'STOPPED');
      final receipt = stamp(state: 'STOPPED', listenerFailureRevision: 'r0');
      channel.current = receipt;
      Future<SettingsWriteResult?> retry(
        SettingsFence after, {
        bool current = true,
      }) => retryListenerFailure(
        channel: channel,
        applied: stopped,
        after: after,
        profileId: 1,
        profileOwner: 'owner',
        mayStart: () => current,
      );
      expect(await retry(stopped), isNull);
      expect(
        await retry(stamp(state: 'STOPPED', listenerFailureRevision: 'old')),
        isNull,
      );
      expect(
        await retry(
          stamp(
            state: 'STOPPED',
            revision: 'new',
            listenerFailureRevision: 'r0',
          ),
        ),
        isNull,
      );
      expect(await retry(stamp(listenerFailureRevision: 'r0')), isNull);
      expect(await retry(receipt, current: false), isNull);
      expect(channel.calls, isEmpty);
      expect((await retry(receipt))?.fence?.configRevision, 'restored');
      expect(channel.calls, ['profileFallback']);
    },
  );

  Future<void> changeIpv6(bool value, {bool vpn = true, bool? original}) async {
    final before = base.copyWith.vpnProps(enable: vpn, systemProxy: false);
    final candidate = before.copyWith(
      configOverrides: before.configOverrides.setField('ipv6', value),
    );
    String render(Config config) => synthesizeEffectiveConfig(
      source: {'ipv6': original ?? !value},
      overrides: config.configOverrides,
    ).yaml;
    channel.runtime = render(before);
    await file.writeAsString(channel.runtime);
    baseline = SettingsRuntimeRecord(
      before,
      channel.runtime,
      configRevision: 'r0',
      profileOwner: 'owner',
    );
    final kind = settingsApplyKind(before, candidate);
    expect(kind, SettingsApplyKind.reload);
    await apply(
      kind: kind,
      candidate: candidate,
      materialized: render(candidate),
    );
  }

  for (final enabled in [true, false]) {
    test('IPv6=$enabled rebuilds the VPN without a system proxy', () async {
      await changeIpv6(enabled);
      expect(channel.calls, ['setupConfig', 'reconfigure', 'sync']);
      expect(channel.vpnIpv6, [enabled]);
      expect(runtimeIpv6(confirmed!.yaml), enabled);
      expect(confirmed!.config.configOverrides.global['ipv6'], enabled);
    });
  }

  test('a disabled VPN needs only the core IPv6 reload', () async {
    await changeIpv6(true, vpn: false);
    expect(channel.calls, ['setupConfig', 'sync']);
    expect(runtimeIpv6(confirmed!.yaml), isTrue);
  });

  test('an unchanged effective IPv6 value does not rebuild the VPN', () async {
    await changeIpv6(true, original: true);
    expect(channel.calls, ['setupConfig', 'sync']);
  });

  test(
    'failed sync restores the previous YAML and VPN IPv6 together',
    () async {
      channel.failSync = true;
      await expectLater(
        changeIpv6(false),
        throwsA(isA<SettingsApplyFailure>()),
      );
      expect(channel.calls, [
        'setupConfig',
        'reconfigure',
        'sync',
        'setupConfig',
        'reconfigure',
        'sync',
      ]);
      expect(channel.vpnIpv6, [false, true]);
      expect(confirmed!.config, baseline.config);
      expect(confirmed!.yaml, baseline.yaml);
      expect(channel.runtime, baseline.yaml);
      expect(await file.readAsString(), baseline.yaml);
    },
  );

  test('reconfigure failure compensates pending B before sync', () async {
    channel.failReconfigure = true;
    await expectLater(
      apply(kind: SettingsApplyKind.vpn),
      throwsA(isA<SettingsApplyFailure>()),
    );
    expect(channel.calls, [
      'setupConfig',
      'reconfigure',
      'setupConfig',
      'sync',
    ]);
    expect(channel.pending, isNull);
    expect(confirmed!.yaml, baseline.yaml);
    expect(channel.runtime, baseline.yaml);
    expect(await file.readAsString(), baseline.yaml);
  });

  test('owned compensation restores YAML and advances its revision', () async {
    channel.failSync = true;
    await expectLater(apply(), throwsA(isA<SettingsApplyFailure>()));
    expect(channel.calls, ['updateConfig', 'sync', 'setupConfig', 'sync']);
    expect(confirmed!.yaml, baseline.yaml);
    expect(channel.runtime, baseline.yaml);
    expect(await file.readAsString(), baseline.yaml);
    expect(confirmed!.configRevision, 'r3');
  });

  test('replacement file cannot be overwritten by compensation', () async {
    channel.failSync = true;
    channel.beforeReturn = (operation) async {
      if (operation == 'sync') await file.writeAsString('new owner');
    };
    await expectLater(apply(), throwsA(isA<SettingsApplyCancelled>()));
    expect(await file.readAsString(), 'new owner');
    expect(confirmed, isNull);
  });

  test('lost reply defers then a fresh request reloads in full', () async {
    channel.lostReply = true;
    await expectLater(apply(), throwsA(isA<SettingsApplyCancelled>()));
    expect(confirmed, isNull);
    expect(channel.calls, ['updateConfig']);
    channel.lostReply = false;
    await apply(group: 'B', initial: channel.current);
    expect(channel.calls, [
      'updateConfig',
      'setupConfig',
      'reconfigure',
      'sync',
    ]);
    expect(confirmed!.yaml, document('B', mode: 'global'));
  });
}
