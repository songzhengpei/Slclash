import 'dart:async';

import 'package:fl_clash/services/diagnostics/beta_diagnostics.dart';
import 'package:fl_clash/services/diagnostics/report.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const channel = MethodChannel('slclash/beta_diagnostics');
const hour = Duration.millisecondsPerHour;
const now = 500000 * hour + 300000;

Map<String, Object> row(
  DiagnosticEvent event, {
  int ago = 0,
  int count = 1,
  int max = -1,
}) {
  final time = now - now % hour - ago * hour;
  return {
    'event': event.name,
    'count': count,
    'hourMs': time,
    'firstMs': time,
    'lastMs': time + 60000,
    'maxMs': max,
    if (event == DiagnosticEvent.mainMemory ||
        event == DiagnosticEvent.remoteMemory)
      'peakMb': 128,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Object> state;
  setUp(() {
    BetaDiagnostics.overrideAvailableForTesting = true;
    calls = [];
    state = {
      'enabled': true,
      'version': '9.9.9',
      'build': 1797422032,
      'sinceMs': now - 30 * hour,
      'nowMs': now,
      'lost': 0,
      'exitHistoryAvailable': true,
      'rows': <Object>[],
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (['record', 'begin', 'end', 'finish'].contains(call.method)) {
        return true;
      }
      return state;
    });
  });
  tearDown(() {
    BetaDiagnostics.overrideAvailableForTesting = null;
    BetaDiagnostics.observerForTesting = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'memory peaks are separate from durations and rounded per process',
    () async {
      final main = row(DiagnosticEvent.mainMemory, count: 3);
      state['rows'] = [
        main,
        row(DiagnosticEvent.mainMemory, ago: 1)..['peakMb'] = 384,
        row(DiagnosticEvent.remoteMemory)..['peakMb'] = 0x7fffffff,
        row(DiagnosticEvent.vpnRecoveryCancelledByStop),
      ];
      final report = DiagnosticReport(
        await BetaDiagnostics.read(),
        hours: 24,
        zh: true,
      );
      expect(report.toText(), contains('主程序内存采样 × 4'));
      expect(report.toText(), contains('样本峰值 ≤ 384 MiB'));
      expect(report.toText(), contains('样本峰值 > 1024 MiB'));
      expect(report.sections.any((s) => s.attention), isFalse);
      main['peakMb'] = 155;
      await expectLater(BetaDiagnostics.read(), throwsFormatException);
    },
  );

  test(
    'disabled acknowledgements suppress future traffic until opt-in',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'setEnabled') return state;
        return false;
      });
      BetaDiagnostics.record(DiagnosticEvent.ipSuccess);
      await Future<void>.delayed(Duration.zero);
      BetaDiagnostics.record(DiagnosticEvent.ipFailed);
      BetaDiagnostics.begin(
        DiagnosticOperation.selection,
      ).finish(DiagnosticEvent.selectionFailed);
      expect(calls, hasLength(1));
      await BetaDiagnostics.setEnabled(true);
      BetaDiagnostics.record(DiagnosticEvent.ipPartial);
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(3));
    },
  );

  test(
    'denominators exclude retries, cancellations and missing confirmations',
    () async {
      state['rows'] = [
        row(DiagnosticEvent.vpnRecovered, count: 3),
        row(DiagnosticEvent.vpnRecoveryFailed),
        row(DiagnosticEvent.vpnRecoveryRetry, count: 5),
        row(DiagnosticEvent.selectionApplied),
        row(DiagnosticEvent.selectionUnconfirmed, count: 3),
        row(DiagnosticEvent.configFallback),
        row(DiagnosticEvent.configApplied, ago: 25, count: 4),
      ];
      final report = DiagnosticReport(
        await BetaDiagnostics.read(),
        hours: 168,
        zh: true,
      );
      final text = report.toText();
      expect(text, contains('恢复成功 × 3 / 4'));
      expect(text, contains('恢复尝试未成功 × 5'));
      expect(text, contains('选择已生效 × 1 / 1'));
      expect(text, contains('已回退至旧配置 × 1 / 5'));
      expect(report.sections.last.lines.join(), contains('恢复成功 × 3'));
    },
  );

  test(
    'scoped tickets close once and never publish across clear or disable',
    () async {
      final old = BetaDiagnostics.begin(DiagnosticOperation.profile);
      await BetaDiagnostics.clear();
      calls.clear();
      old.recordSource(0);
      old.finish(DiagnosticEvent.profileUpdated);
      expect(calls, isEmpty);

      final lookup = BetaDiagnostics.begin(DiagnosticOperation.ip);
      lookup.recordSource(0);
      lookup.finish(DiagnosticEvent.ipPartial, durationMs: 1153);
      lookup.finish(DiagnosticEvent.ipFailed);
      lookup.recordSource(1);
      lookup.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((call) => call.method), ['begin', 'record', 'finish']);
      expect(calls.last.arguments, {
        ...Map<Object?, Object?>.from(calls.first.arguments as Map),
        'event': 'ipPartial',
        'durationMs': 1153,
      });
      expect(calls.first.arguments['operation'], 'ip');
      expect(calls.first.arguments['ticket'], greaterThan(0));

      final late = BetaDiagnostics.begin(DiagnosticOperation.restore);
      state.addAll({
        'enabled': false,
        'sinceMs': 0,
        'exitHistoryAvailable': false,
      });
      await BetaDiagnostics.setEnabled(false);
      calls.clear();
      late.finish(DiagnosticEvent.restorePartial);
      BetaDiagnostics.begin(DiagnosticOperation.selection).cancel();
      expect(calls, isEmpty);
    },
  );

  test(
    'core operations skip durable tracking and cancellation is idempotent',
    () async {
      BetaDiagnostics.begin(
        DiagnosticOperation.core,
      ).finish(DiagnosticEvent.coreNotReady);
      final operation = BetaDiagnostics.begin(DiagnosticOperation.probe);
      operation.cancel();
      operation.cancel();
      operation.finish(DiagnosticEvent.probeFinished);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((call) => call.method), ['record', 'begin', 'end']);
    },
  );

  test(
    'a delayed resource check starts only in the original interval',
    () async {
      final before = BetaDiagnostics.scope();
      expect(calls, isEmpty);
      await BetaDiagnostics.clear();
      calls.clear();
      before
          .begin(DiagnosticOperation.resource)
          .finish(DiagnosticEvent.resourceFailed);
      expect(calls, isEmpty);
      final current = BetaDiagnostics.scope();
      expect(calls, isEmpty);
      current
          .begin(DiagnosticOperation.resource)
          .finish(DiagnosticEvent.resourceSuccess);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((call) => call.method), ['begin', 'finish']);
    },
  );

  test('only the matching Beta release and standard Profile can record', () {
    late String id;
    bool matches({
      bool profile = false,
      bool release = true,
      String environment = 'beta',
    }) => BetaDiagnostics.matchesPackage(
      () => id,
      profile: profile,
      release: release,
      environment: environment,
    );
    bool standardProfile() =>
        matches(profile: true, release: false, environment: '');
    expect(matches(), isFalse);
    expect(standardProfile(), isFalse);
    for (final suffix in ['dev', 'qa17.profile', 'profile.dev']) {
      id = 'com.slclash.app.$suffix';
      expect(matches(), isFalse);
      expect(standardProfile(), isFalse);
    }
    id = 'com.slclash.app.profile';
    expect(standardProfile(), isTrue);
    expect(matches(profile: true, release: false), isTrue);
    expect(matches(), isFalse);
    expect(matches(release: false), isFalse);
    id = 'com.slclash.app';
    expect(matches(), isTrue);
    expect(matches(environment: 'stable'), isFalse);
    expect(matches(environment: ''), isFalse);
    expect(matches(release: false), isFalse);
    expect(standardProfile(), isFalse);
  });

  test(
    'summary and export label distinguish builds with identical versions',
    () async {
      final snapshot = await BetaDiagnostics.read();
      for (final source in DiagnosticBuild.values) {
        final report = DiagnosticReport(
          snapshot,
          hours: 24,
          zh: true,
          source: source,
        );
        final label = source == DiagnosticBuild.profile ? 'Profile' : 'Beta';
        expect(
          report.toText(),
          startsWith('SlClash $label 9.9.9 (1797422032)'),
        );
        expect(report.fileName, 'SlClash-$label-1797422032-24h.txt');
      }
    },
  );

  test(
    'degraded configuration is distinct from a confirmed rollback',
    () async {
      state['rows'] = [
        row(DiagnosticEvent.configDegraded),
        row(DiagnosticEvent.configApplied, count: 4),
      ];
      final report = DiagnosticReport(
        await BetaDiagnostics.read(),
        hours: 24,
        zh: true,
      );
      expect(report.sections.single.attention, isTrue);
      expect(report.toText(), contains('已启用降级配置 × 1 / 5'));
      expect(report.toText(), isNot(contains('已回退至旧配置')));
    },
  );

  test('non-beta builds send nothing and cannot read or enable', () async {
    BetaDiagnostics.overrideAvailableForTesting = null;
    BetaDiagnostics.record(DiagnosticEvent.ipSuccess);
    expect(BetaDiagnostics.available, isFalse);
    await expectLater(BetaDiagnostics.read(), throwsStateError);
    await expectLater(BetaDiagnostics.setEnabled(true), throwsStateError);
    expect(calls, isEmpty);
  });

  test(
    'only typed app events and fixed source numbers cross the bridge',
    () async {
      BetaDiagnostics.record(DiagnosticEvent.exitCrash);
      BetaDiagnostics.record(DiagnosticEvent.vpnUnexpectedRestart);
      BetaDiagnostics.recordSource(-1);
      BetaDiagnostics.recordSource(6);
      BetaDiagnostics.recordSource(5);
      BetaDiagnostics.record(DiagnosticEvent.ipPartial, durationMs: 1100);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((call) => call.arguments), [
        {'event': 'ipSource6'},
        {'event': 'ipPartial', 'durationMs': 1100},
      ]);
      state.addAll({
        'enabled': false,
        'sinceMs': 0,
        'exitHistoryAvailable': false,
      });
      await BetaDiagnostics.setEnabled(false);
      expect(calls.last.arguments, false);
      calls.clear();
      BetaDiagnostics.record(DiagnosticEvent.ipFailed);
      expect(calls, isEmpty);
    },
  );

  test(
    'a blocked recorder is bounded and late calls cannot undo a clear',
    () async {
      final gate = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'record') {
          await gate.future;
          return null;
        }
        return state;
      });
      for (var i = 0; i < 50; i++) {
        BetaDiagnostics.record(DiagnosticEvent.ipPartial);
      }
      expect((await BetaDiagnostics.read()).lost, 18);
      expect(calls.where((call) => call.method == 'record'), hasLength(32));
      await BetaDiagnostics.clear();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect((await BetaDiagnostics.read()).lost, 0);
    },
  );

  test(
    'unknown event, impossible duration and untrusted version rejected',
    () async {
      final item = row(DiagnosticEvent.ipFailed);
      state['rows'] = [item];
      item['event'] = 'private.example';
      await expectLater(BetaDiagnostics.read(), throwsFormatException);
      item['event'] = 'ipFailed';
      item['maxMs'] = 17;
      await expectLater(BetaDiagnostics.read(), throwsFormatException);
      item['maxMs'] = -1;
      state['version'] = '9.9.9?private';
      await expectLater(BetaDiagnostics.read(), throwsFormatException);
    },
  );

  test(
    'two real lookups, four sub-failures, no count inflation or raw text',
    () async {
      state['rows'] = [
        row(DiagnosticEvent.ipPartial, max: 500),
        row(DiagnosticEvent.ipPartial, ago: 2, max: 2000),
        row(DiagnosticEvent.ipSource1, count: 3),
        row(DiagnosticEvent.ipSource5),
        row(DiagnosticEvent.ipSourceNetwork, count: 4),
        row(DiagnosticEvent.ipCancelled),
        row(DiagnosticEvent.ipFailed, ago: 25),
      ];
      state['raw'] = 'private.example';
      final snapshot = await BetaDiagnostics.read();
      final daily = DiagnosticReport(snapshot, hours: 24, zh: true);
      expect(daily.heading, contains('出口查询完成 2 次，成功 2 次，整轮失败 0 次'));
      expect(daily.heading, contains('来源报错 4 次'));
      expect(daily.sections.single.attention, false);
      expect(daily.toText(), contains('最长 1000–2000 ms'));
      expect(daily.toText(), isNot(contains('private.example')));
      final weekly = DiagnosticReport(snapshot, hours: 168, zh: true);
      expect(weekly.heading, contains('整轮失败 1 次'));
      expect(weekly.sections.first.attention, true);
      expect(weekly.sections.last.title, '每日小结');
      expect(weekly.sections.last.lines.length, greaterThanOrEqualTo(3));
    },
  );

  test('missing samples, lost events and exit history are explicit', () async {
    state.addAll({'lost': 10, 'exitHistoryAvailable': false});
    final report = DiagnosticReport(
      await BetaDiagnostics.read(),
      hours: 24,
      zh: false,
    );
    expect(report.heading, contains('10 missing records'));
    expect(report.heading, contains('Status unknown'));
    expect(report.heading, contains('exit history unavailable'));
    expect(report.sections, isEmpty);
  });

  test(
    'all supported events can be summarized and high priority shown first',
    () async {
      state['rows'] = DiagnosticEvent.values
          .map((event) => row(event))
          .toList();
      final report = DiagnosticReport(
        await BetaDiagnostics.read(),
        hours: 24,
        zh: true,
      );
      expect(report.sections.first.attention, isTrue);
      expect(report.sections.first.title, '代理与内核');
      expect(
        report.sections.first.lines.first,
        startsWith('确认停止后又运行（同一代理进程内未观察到新启动请求，跨进程无法判断） × 1'),
      );
      expect(
        report.sections.expand((s) => s.lines),
        hasLength(DiagnosticEvent.values.length),
      );
      expect(report.toText(), contains('已回退至旧配置'));
      expect(report.toText(), contains('选择结果未确认'));
      expect(report.toText(), contains('撤销恢复权限待确认'));
      expect(report.toText(), contains('监听失败尝试（含重试）'));
      expect(report.toText(), contains('切换配置后保留保护'));
      expect(report.toText(), contains('内核解析配置失败'));
      expect(report.toText(), contains('来源 6 首个有效响应'));
      expect(report.heading, contains('按小时汇总'));
    },
  );

  test(
    '16 blocked starts retain 16 reserved terminal results even under detail pressure',
    () async {
      final gate = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return state;
        calls.add(call);
        await gate.future;
        return true;
      });
      try {
        final tickets = List.generate(
          16,
          (_) => BetaDiagnostics.begin(DiagnosticOperation.ip),
        );
        tickets.first.recordSource(0);
        for (final ticket in tickets) {
          ticket.finish(DiagnosticEvent.ipFailed);
          ticket.finish(DiagnosticEvent.ipSuccess);
        }
        expect(calls.map((c) => c.method), [
          ...List.filled(16, 'begin'),
          ...List.filled(16, 'finish'),
        ]);
        final starts = calls
            .take(16)
            .map((c) => c.arguments['ticket'])
            .toList();
        expect(starts.toSet(), hasLength(16));
        expect(calls.skip(16).map((c) => c.arguments['ticket']), starts);
        expect(
          calls.skip(16).every((c) => c.arguments['event'] == 'ipFailed'),
          isTrue,
        );
        expect((await BetaDiagnostics.read()).lost, 1);
      } finally {
        gate.complete();
        await Future<void>.delayed(Duration.zero);
      }
    },
  );

  test('unknown acknowledgements do not claim confirmed losses', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'record' ? null : state,
    );
    BetaDiagnostics.record(DiagnosticEvent.coreTransportUnknown);
    await Future<void>.delayed(Duration.zero);
    final snapshot = await BetaDiagnostics.read();
    expect(snapshot.lost, 0);
    expect(snapshot.unconfirmed, 1);
    expect(
      DiagnosticReport(snapshot, hours: 24, zh: true).heading,
      contains('记录回执未确认'),
    );
    expect((await BetaDiagnostics.clear()).unconfirmed, 0);
  });

  test(
    'only aggregate event types can transmit bounded positive counts',
    () async {
      BetaDiagnostics.record(DiagnosticEvent.probeHealthAttempted, count: 117);
      BetaDiagnostics.record(DiagnosticEvent.probeGptValid, count: 0);
      BetaDiagnostics.record(
        DiagnosticEvent.probeYoutubePassed,
        count: 1000001,
      );
      BetaDiagnostics.record(DiagnosticEvent.providerRefreshed, count: 2);
      BetaDiagnostics.record(DiagnosticEvent.remoteConfirmed);
      BetaDiagnostics.begin(
        DiagnosticOperation.profile,
      ).finish(DiagnosticEvent.remoteExitCrash);
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((c) => c.method), ['record', 'begin', 'end']);
      expect(calls.first.arguments, {
        'event': 'probeHealthAttempted',
        'count': 117,
      });
    },
  );

  test(
    'task breakdown is closed, grouped and independent of unattributed history',
    () async {
      final item = row(DiagnosticEvent.operationPending, count: 3)
        ..['tasks'] = {
          'backupSave': {'count': 1, 'maxMs': 300000},
          'providerRefresh': {'count': 2, 'maxMs': 0x7fffffff},
        };
      state['rows'] = [
        item,
        row(DiagnosticEvent.operationInterrupted)
          ..['tasks'] = {
            'profile': {'count': 1, 'maxMs': -1},
          },
        row(DiagnosticEvent.operationInterrupted, ago: 1),
      ];
      final report = DiagnosticReport(
        await BetaDiagnostics.read(),
        hours: 24,
        zh: true,
      );
      expect(report.toText(), contains('备份保存 × 1（最长等待 60000–300000 ms）'));
      expect(report.toText(), contains('手动刷新来源 × 2（最长等待 > 300 s）'));
      expect(report.toText(), contains('重启时发现操作未结束 × 2'));
      expect(report.toText(), contains('订阅更新 × 1'));
      for (final invalid in [
        {
          'private.example': {'count': 1, 'maxMs': 100},
        },
        {
          'core': {'count': 1, 'maxMs': 100},
        },
        {
          'restore': {'count': 4, 'maxMs': 100},
        },
        {
          'restore': {'count': 1, 'maxMs': 17},
        },
      ]) {
        item['tasks'] = invalid;
        await expectLater(BetaDiagnostics.read(), throwsFormatException);
      }
      item['event'] = 'ipSuccess';
      item['tasks'] = {
        'profile': {'count': 1, 'maxMs': -1},
      };
      await expectLater(BetaDiagnostics.read(), throwsFormatException);
    },
  );

  test(
    'VPN confirmations are historical and exits are attributed separately',
    () async {
      state['rows'] = [
        row(DiagnosticEvent.remoteConfirmed, ago: 25),
        row(DiagnosticEvent.exitCrash),
        row(DiagnosticEvent.remoteExitCrash, count: 2),
        row(DiagnosticEvent.remoteCoverageGap),
        row(DiagnosticEvent.diagnosticWriteFailed),
      ];
      final snapshot = await BetaDiagnostics.read();
      final daily = DiagnosticReport(snapshot, hours: 24, zh: true);
      expect(daily.heading, isNot(contains('未见代理进程确认')));
      expect(daily.remoteLastConfirmedMs, isNull);
      expect(daily.toText(), contains('主程序崩溃 × 1'));
      expect(daily.toText(), contains('代理进程崩溃 × 2'));
      expect(
        daily.sections.firstWhere((s) => s.title == '体检记录状态').attention,
        isTrue,
      );
      final dailyEn = DiagnosticReport(snapshot, hours: 24, zh: false);
      expect(
        dailyEn.heading,
        isNot(contains('No VPN recorder confirmation')),
      );
      final weekly = DiagnosticReport(snapshot, hours: 168, zh: true);
      expect(weekly.remoteLastConfirmedMs, isNotNull);
      expect(weekly.heading, contains('代理进程最近确认记录于'));
      expect(weekly.heading, contains('不代表当前仍在运行'));
      expect(weekly.heading, contains('最多 64 条'));
      final weeklyEn = DiagnosticReport(snapshot, hours: 168, zh: false);
      expect(weeklyEn.heading, contains('VPN recording last confirmed at'));
    },
  );

  test(
    'a series requires one source, non-overlap and explicit results',
    () async {
      await BetaDiagnostics.read();
      const key = 'private.example';
      DiagnosticTicket begin([Object? context = key]) => BetaDiagnostics.begin(
        DiagnosticOperation.providerRefresh,
        contextKey: context,
      );
      void fail() => begin().finish(DiagnosticEvent.providerRefreshFailed);
      void success() => begin().finish(DiagnosticEvent.providerRefreshed);
      fail();
      success();
      fail();
      fail();
      fail();
      success();
      await Future<void>.delayed(Duration.zero);
      Iterable<MethodCall> summaries() =>
          calls.where((c) => c.method == 'record');
      expect(summaries().map((c) => c.arguments['event']), [
        'providerRecovered',
        'providerStreak',
        'providerStreak',
        'providerRecovered',
      ]);
      expect(summaries().elementAt(1).arguments['count'], 2);
      expect(summaries().elementAt(2).arguments['count'], 3);
      expect(summaries().last.arguments['durationMs'], greaterThanOrEqualTo(0));
      expect(calls.toString(), isNot(contains(key)));
      calls.clear();
      fail();
      begin('other').finish(DiagnosticEvent.providerRefreshed);
      fail();
      begin().cancel();
      success();
      fail();
      begin().finish(DiagnosticEvent.providerRefreshUnknown);
      success();
      await Future<void>.delayed(Duration.zero);
      final stale = begin();
      fail();
      stale.finish(DiagnosticEvent.providerRefreshFailed);
      success();
      fail();
      await BetaDiagnostics.clear();
      success();
      await Future<void>.delayed(Duration.zero);
      expect(summaries(), isEmpty);
    },
  );

  test(
    'terminal totals exclude unconfirmed actions and runs use peak across hours',
    () async {
      state['rows'] = [
        row(DiagnosticEvent.providerReady),
        row(DiagnosticEvent.providerRefreshFailed),
        row(DiagnosticEvent.providerRefreshUnknown, count: 7),
        row(DiagnosticEvent.providerRefreshed, count: 2),
        row(DiagnosticEvent.providerAutoFailed, count: 5),
        row(DiagnosticEvent.profileStreak, count: 2),
        row(DiagnosticEvent.profileStreak, count: 3, ago: 1),
        row(DiagnosticEvent.backupCreated),
        row(DiagnosticEvent.backupSaveFailed),
        row(DiagnosticEvent.resourceSuccess),
        row(DiagnosticEvent.resourceUnconfirmed),
      ];
      final report = DiagnosticReport(
        await BetaDiagnostics.read(),
        hours: 24,
        zh: true,
      );
      expect(report.toText(), contains('来源已就绪 × 1 / 1'));
      expect(report.toText(), contains('手动刷新来源失败 × 1 / 3'));
      expect(report.toText(), contains('手动刷新来源成功 × 2 / 3'));
      expect(report.toText(), contains('连续更新失败 最长 3 次'));
      expect(report.toText(), contains('已生成备份包 × 1 / 1'));
      expect(report.toText(), contains('备份保存失败 × 1 / 1'));
      expect(report.toText(), contains('资源更新成功 × 1 / 1'));
    },
  );
}
