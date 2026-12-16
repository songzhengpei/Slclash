import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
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
}) => SettingsFence(
  sessionId: id,
  state: state,
  epoch: epoch,
  configRevision: revision,
);

class _Service extends Fake implements Service {
  _Service(this.file);
  final File file;
  SettingsFence? current = stamp();
  final calls = <String>[];
  String runtime = document('A');
  Future<void> Function(String operation)? beforeReturn;
  bool lostReply = false;
  bool failSync = false;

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
      if (currentSha256 != null &&
          currentSha256 !=
              sha256.convert(await file.readAsBytes()).toString()) {
        return rejected;
      }
      await file.writeAsBytes(bytes);
      if (operation == 'updateConfig') {
        expect(jsonDecode(data), {'mode': 'global'});
        runtime = document('A', mode: 'global');
      } else {
        runtime = utf8.decode(bytes);
      }
      current = stamp(revision: 'r$count', epoch: expected.epoch);
    } else if (operation == 'reconfigure') {
      current = stamp(revision: expected.configRevision, epoch: 'e$count');
    } else if (operation == 'sync' && failSync) {
      failSync = false;
      result = 'failed';
    }
    final receipt = current;
    await beforeReturn?.call(operation);
    return lostReply
        ? rejected
        : SettingsWriteResult(message: result, fence: receipt);
  }
}

void main() {
  late Directory directory;
  late File file;
  late _Service channel;
  late SettingsRuntimeRecord baseline;
  SettingsRuntimeRecord? confirmed;
  var invalidated = false;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('settings-commit-');
    file = File(p.join(directory.path, 'config.yaml'));
    channel = _Service(file);
    await file.writeAsString(channel.runtime);
    baseline = SettingsRuntimeRecord(
      base,
      channel.runtime,
      configRevision: 'r0',
    );
    confirmed = null;
    invalidated = false;
  });
  tearDown(() async {
    expect(directory.listSync().map((entry) => entry.path), [file.path]);
    await directory.delete(recursive: true);
  });

  Future<void> apply({String group = 'A', SettingsFence? initial}) =>
      commitRunningSettings(
        channel: channel,
        initial: initial ?? stamp(),
        previous: baseline,
        kind: SettingsApplyKind.hot,
        candidate: changed,
        materialized: document(group, mode: 'global'),
        configFile: file,
        setupData: '{}',
        syncData: (_) => '{}',
        active: () => true,
        invalidateDigest: () => invalidated = true,
        replacedProviders: () {},
        acknowledge: (config, text, revision) {
          confirmed = SettingsRuntimeRecord(
            config,
            text,
            configRevision: revision,
          );
        },
      );

  bool skip(String text, SettingsFence? remote) => canSkipProfileSetup(
    record: confirmed,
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
