import 'dart:convert';

import 'package:fl_clash/providers/runtime_editor.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:fl_clash/views/config/runtime_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_screenshots.dart';
import 'runtime_view_test.dart' show exampleRuntime;
import 'tools_settings_test.dart' show mountTools;

RuntimeInspection _fixture({
  bool previous = false,
  bool pending = false,
  bool resources = false,
  bool morePorts = false,
  String dnsListen = '127.0.0.1:1053',
}) {
  final base = exampleRuntime().draft;
  final data = <String, dynamic>{
    ...base.values,
    if (morePorts) ...{
      'dns': {
        ...?base.values['dns'] as Map?,
        'enable': true,
        'listen': dnsListen,
      },
      'external-controller': '127.0.0.1:9090',
      'ss-config': 'ss://TEST_PRIVATE',
      'vmess-config': 'vmess://TEST_PRIVATE',
      'tuic-server': {
        'enable': true,
        'token': ['TEST_PRIVATE'],
      },
      'tunnels': ['tcp,TEST_PRIVATE', 'udp,TEST_PRIVATE'],
    },
    if (resources) ...{
      'ntp': {'enable': true, 'interval': 30, 'write-to-system': true},
      'geo-auto-update': true,
      'geo-update-interval': 24,
      'keep-alive-interval': 30,
      'keep-alive-idle': 20,
      'disable-keep-alive': true,
      'etag-support': true,
      'global-ua': 'TEST_PRIVATE',
      'experimental': {
        'quic-go-disable-gso': false,
        'quic-go-disable-ecn': false,
        'dialer-ip4p-convert': true,
      },
    },
    'tun': {'enable': false, 'mtu': 1400},
    'listeners': [
      {'type': 'socks', 'name': 'TEST_PRIVATE', 'port': 8070},
      {
        'type': 'mixed',
        'name': 'TEST_PRIVATE_2',
        'users': <dynamic>[],
        'listen': '127.0.0.1',
        'port': 8071,
      },
    ],
  };
  final doc = RuntimeDocument(
    RuntimeInput(
      (
        source: {'mode': 'rule', 'port': 7890, 'socks-port': 7891},
        normalized: {...data, 'mixed-port': 0},
      ),
      {},
      '1/owner',
      version: 'v2',
    ),
    data,
    data,
    {},
    true,
    true,
  );
  final draft = RuntimeDraft(doc, base.settings);
  if (pending) draft.update(['mixed-port'], 8411);
  final old = {...data, 'mixed-port': 7999, 'old-field': 4};
  final confirmed = previous
      ? RuntimeDocument(
          const RuntimeInput(null, {}, '1/owner', version: 'v1'),
          old,
          old,
          {},
          true,
          false,
        )
      : doc;
  return RuntimeInspection(
    draft,
    profileName: '示例订阅',
    status: InspectionStatus.received,
    sampledAt: DateTime(2026, 5, 6, 11, 30, 45),
    confirmed: SettingsRuntimeRecord(base.settings, '', document: confirmed),
    readback: {
      'live': {
        'mode': 'Rule',
        'mixed-port': 7999,
        'ipv6': false,
        'tcp-concurrent': true,
        if (resources) ...{
          'disable-keep-alive': true,
          'experimental': {'quic-go-disable-gso': true},
        },
      },
      'parsed': {
        'dns': {'enable': true, 'ipv6': false},
      },
      'parsedCounts': {'rules': 2, 'listeners': 2, if (morePorts) 'tunnels': 2},
      if (morePorts) ...{
        'dnsListenerStarted': true,
        'controllerStarted': true,
        'legacyStarted': {
          'ss-config': true,
          'vmess-config': false,
          'tuic-server': true,
        },
        'tunnelStarted': [true, false],
      },
      'inboundStarted': [true, false],
      'android': {
        'enable': true,
        'ipv6': true,
        'mtu': 9000,
        'systemProxyRequested': true,
        'stack': 'mixed',
        'accessMode': 'all',
        'receipt': {
          'instance': 1,
          'enable': true,
          'ipv6': true,
          'mtu': 9000,
          'established': true,
          'tunStarted': true,
          'proxy': 'associated',
          'stack': 'mixed',
          'accessMode': 'all',
          'routeCount': 3,
          'dnsServerCount': 1,
        },
      },
    },
  );
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _field(
  WidgetTester tester,
  String path, {
  bool details = true,
}) async {
  final row = find.byKey(
    ValueKey('runtime-field-${jsonEncode(path.split('.'))}'),
  );
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.longPress(row);
  await tester.pumpAndSettle();
  if (details) {
    await tester.tap(find.byKey(const ValueKey('runtime-field-details')));
    await tester.pumpAndSettle();
  }
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _openDns(WidgetTester tester, {bool global = false}) async {
  await _tap(tester, 'DNS');
  final details = find.byKey(const ValueKey('runtime-dns-details'));
  expect(find.textContaining('VPN IPv6 ·'), findsNothing);
  expect(find.textContaining('Fake-IP · IPv4'), findsNothing);
  if (global) {
    expect(details, findsNothing);
    return;
  }
  await tester.tap(details);
  await tester.pumpAndSettle();
  expect(find.textContaining('VPN IPv6 ·'), findsOneWidget);
}

Future<void> _connectionInfo(WidgetTester tester) async {
  await tester.tap(find.byTooltip('更多设置'));
  await tester.pumpAndSettle();
  await _tap(tester, '连接信息');
  expect(find.textContaining('上次刷新 11:30:45'), findsOneWidget);
}

void main() {
  configureAuditFonts();

  for (final scenario in [
    'waiting',
    'received',
    'failed',
    'previous',
    'draft',
    'stopped',
    'unknown',
    'timeout',
  ]) {
    testWidgets('NTP receipt and system write are distinct $scenario', (
      tester,
    ) async {
      final sample = _fixture(
        resources: true,
        previous: scenario == 'previous',
        pending: scenario == 'draft',
      );
      sample.readback['live']['ntp'] = {'enable': scenario != 'stopped'};
      sample.readback['clockService'] = {
        'received': scenario == 'unknown'
            ? 'PRIVATE_RESPONSE'
            : scenario != 'waiting',
        'writeFailed': scenario == 'failed',
      };
      await mountTools(
        tester,
        width: 320,
        scale: 1.3,
        dark: scenario == 'failed',
        page: RuntimeView(
          preview: sample,
          initialFields: true,
          initialQuery: 'ntp.enable',
        ),
      );
      await tester.pumpAndSettle();
      await _field(tester, 'ntp.enable');
      if (scenario == 'timeout') {
        expect(find.textContaining('已收到校时响应'), findsOneWidget);
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
      }
      expect(
        find.textContaining('已收到校时响应'),
        {'received', 'failed'}.contains(scenario)
            ? findsOneWidget
            : findsNothing,
      );
      expect(
        find.textContaining('写入系统时钟失败'),
        scenario == 'failed' ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('尚未收到校时响应'),
        scenario == 'waiting' ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('PRIVATE_RESPONSE', skipOffstage: false),
        findsNothing,
      );
      if (scenario == 'failed') await captureAudit(tester, 'ntp-failed');
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('resource schedule and clock controls explain Android behavior', (
    tester,
  ) async {
    await mountTools(
      tester,
      width: 320,
      scale: 1.3,
      page: RuntimeView(preview: _fixture(resources: true)),
    );
    for (final (key, hint) in [
      ('external-doh-server', '控制器密钥不保护'),
      ('external-controller', '仅限本机访问。其他应用也能访问本机端口'),
      ('ntp.interval', '间隔为零时不启动'),
      ('ntp.write-to-system', '写入系统时钟需要系统权限'),
      ('geo-auto-update', '资源页单独设置'),
      ('geo-update-interval', '资源页单独设置'),
    ]) {
      await tester.enterText(find.byType(TextField), key);
      await tester.pumpAndSettle();
      await _field(tester, key);
      expect(find.textContaining(hint), findsOneWidget);
      if (key == 'geo-auto-update') await captureAudit(tester, 'geo-schedule');
      await _back(tester);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('resource flags and Android keep-alive explain process limits', (
    tester,
  ) async {
    final fixture = _fixture(resources: true);
    fixture.draft.update(['disable-keep-alive'], false);
    await mountTools(
      tester,
      width: 320,
      scale: 1.3,
      page: RuntimeView(preview: fixture),
    );
    for (final (key, hint) in [
      ('keep-alive-interval', 'Android 版内核'),
      ('keep-alive-idle', 'Android 版内核'),
      ('disable-keep-alive', 'Android 版内核'),
      ('experimental.quic-go-disable-gso', '新建 QUIC'),
      ('experimental.quic-go-disable-ecn', '新建 QUIC'),
      ('experimental.dialer-ip4p-convert', 'IP4P 格式的 IPv6 地址中提取 IPv4'),
      ('etag-support', '条件请求'),
      ('global-ua', '资源请求'),
    ]) {
      await tester.enterText(find.byType(TextField), key);
      await tester.pumpAndSettle();
      await _field(tester, key);
      if (key == 'keep-alive-interval' || key.endsWith('-gso')) {
        await captureAudit(tester, key);
      }
      if (key.endsWith('-gso')) {
        expect(find.text('内核运行   已禁用'), findsWidgets);
        expect(find.textContaining('已保存配置预计未禁用'), findsOneWidget);
        expect(find.text('experimental / quic-go-disable-gso'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      expect(find.textContaining(hint), findsOneWidget);
      expect(find.textContaining('保存后预计启用保活'), findsNothing);
      await _back(tester);
    }
  });

  testWidgets('direct field route returns to the caller in one back action', (
    tester,
  ) async {
    await mountTools(
      tester,
      page: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    RuntimeView(preview: _fixture(), initialFields: true),
              ),
            ),
            child: const Text('字段入口'),
          ),
        ),
      ),
    );
    await _tap(tester, '字段入口');
    expect(find.byType(RuntimeView), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('字段入口'), findsOneWidget);
    expect(find.byType(RuntimeView), findsNothing);
  });

  test(
    'enum and set semantics never reorder rules or silently merge duplicate names',
    () {
      expect(equivalentValue(['mode'], 'Rule', 'rule'), isTrue);
      expect(equivalentValue(['tun', 'stack'], 'gVisor', 'gvisor'), isTrue);
      expect(equivalentValue(['tun', 'include-uid'], [1, 2], [2, 1]), isTrue);
      expect(equivalentValue(['rules'], ['A', 'B'], ['B', 'A']), isFalse);
      const a = {'name': 'alpha', 'type': 'socks5'};
      const b = {'name': 'beta', 'type': 'http'};
      expect(equivalentValue(['proxies'], [a, b], [b, a]), isTrue);
      expect(equivalentValue(['proxies'], [a, b, a], [b, a, a]), isFalse);
    },
  );
  test('old submission, changed source and unsaved change are independent', () {
    final snapshot = _fixture(previous: true, pending: true);
    final projection = RuntimeProjection(
      snapshot.draft,
      confirmed: snapshot.confirmed!.document,
    );
    expect(projection.previous, isTrue);
    final reasons = projection.compare([
      'mixed-port',
    ], snapshot.readback).reasons;
    expect(
      reasons,
      containsAll([RuntimeDifference.draft, RuntimeDifference.version]),
    );
    expect(reasons, isNot(contains(RuntimeDifference.live)));
    expect(
      projection.compare(['old-field'], snapshot.readback).main,
      RuntimeDifference.version,
    );
    expect(
      projection.compare(['listeners'], snapshot.readback).main,
      RuntimeDifference.countOnly,
    );
    expect(
      projection.compare(['port'], snapshot.readback).main,
      RuntimeDifference.unverified,
    );
    expect(projection.compare(['mode'], snapshot.readback).main, isNull);
    expect(
      projection
          .compare(
            ['global-ua'],
            {
              'matchesParsed': {'global-ua': false},
            },
          )
          .main,
      RuntimeDifference.parsedMismatch,
    );
    expect(
      projection.compare(['dns', 'ipv6'], snapshot.readback).main,
      RuntimeDifference.noBaseline,
    );
  });

  testWidgets(
    'render previous reading alongside latest expectation and draft',
    (tester) async {
      await mountTools(
        tester,
        page: RuntimeView(
          preview: _fixture(previous: true, pending: true),
          initialFilter: RuntimeFilter.differences,
          initialQuery: 'mixed-port',
        ),
      );
      expect(find.text('上次的设置仍在使用'), findsOneWidget);
      expect(find.textContaining('上一版运行中 · 7999'), findsOneWidget);
      await _field(tester, 'mixed-port');
      expect(find.textContaining('上一版提交 7999 · 当前预计 7892'), findsOneWidget);
      expect(find.textContaining('保存后预计8411'), findsOneWidget);
      expect(find.text('实际使用的值不同'), findsNothing);
      await captureAudit(tester, 'previous');
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('暂时无法确认当前状态'), findsOneWidget);
      expect(find.textContaining('上一版运行'), findsNothing);
      expect(find.textContaining('保存后预计8411'), findsOneWidget);
    },
  );

  testWidgets('pinning is explicit and source history folds repeated stages', (
    tester,
  ) async {
    final sample = _fixture();
    await mountTools(
      tester,
      page: RuntimeView(preview: sample, initialQuery: 'mixed-port'),
    );
    await _field(tester, 'mixed-port', details: false);
    expect(find.text('删除此项'), findsNothing);
    expect(find.byKey(const ValueKey('runtime-field-pin')), findsNothing);
    await _tap(tester, '详情');
    expect(find.textContaining('配置中 7890–7891 已占用'), findsOneWidget);
    await captureAudit(tester, 'port');
    expect(find.textContaining('其他来源（'), findsOneWidget);
    await _tap(tester, '固定原值 · 7892');
    expect(sample.draft.pinned, contains('["mixed-port"]'));
    expect(sample.draft.values['mixed-port'], 7892);
    await _field(tester, 'mixed-port', details: false);
    await _tap(tester, '恢复跟随 · 7892');
    expect(sample.draft.pinned, isEmpty);
    expect(sample.draft.dirty, isFalse);
  });

  testWidgets(
    'differences separate counts and value-only evidence from mismatches',
    (tester) async {
      await mountTools(
        tester,
        page: RuntimeView(
          preview: _fixture(),
          initialFilter: RuntimeFilter.differences,
        ),
      );
      expect(find.text('实际使用的值不同'), findsOneWidget);
      expect(find.text('数量待核对'), findsOneWidget);
      expect(find.text('没有可对比的设置'), findsOneWidget);
      await captureAudit(tester, 'differences');
      await tester.enterText(find.byType(TextField), 'listeners');
      await tester.pumpAndSettle();
      expect(find.text('仅数量相同 · 未计入差异'), findsOneWidget);
      expect(find.text('与当前运行对比 · 0'), findsOneWidget);
      expect(find.textContaining('读取到 2 项，仅核对数量'), findsOneWidget);
      await _field(tester, 'listeners');
      expect(find.textContaining('内容与实际使用情况未核实'), findsOneWidget);
    },
  );

  testWidgets(
    'same-value pin in a named row reaches review and can inherit again',
    (tester) async {
      final base = exampleRuntime().draft;
      final data = <String, dynamic>{
        ...base.values,
        'proxies': [
          {'type': 'socks5', 'name': 'Example', 'udp': true},
        ],
      };
      final doc = RuntimeDocument(
        RuntimeInput((source: data, normalized: data), {}, '1/owner'),
        data,
        data,
        {},
        true,
        true,
      );
      final draft = RuntimeDraft(doc, base.settings);
      await mountTools(
        tester,
        page: RuntimeView(
          preview: RuntimeInspection(draft),
          initialQuery: 'proxies.0.udp',
        ),
      );
      await _field(tester, 'proxies.0.udp');
      await _tap(tester, '固定原值 · 开启');
      expect(draft.isPinned(['proxies', '0', 'udp']), isTrue);
      await _tap(tester, '查看修改');
      expect(find.textContaining('固定当前值 · proxies.0.udp · 开启'), findsOneWidget);
      await _tap(tester, '取消');
      await _field(tester, 'proxies.0.udp', details: false);
      await _tap(tester, '恢复跟随 · 开启');
      expect(draft.dirty, isFalse);
    },
  );

  testWidgets(
    'English narrow layout distinguishes missing readings from no filter matches',
    (tester) async {
      final sample = _fixture();
      await mountTools(
        tester,
        width: 320,
        scale: 1.3,
        locale: const Locale('en', 'US'),
        page: RuntimeView(preview: sample),
      );
      await _tap(tester, 'Compare with current settings');
      await tester.enterText(find.byType(TextField), 'missing-key');
      await tester.pumpAndSettle();
      expect(find.text('No entries'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'socks-port');
      await tester.pumpAndSettle();
      expect(find.text('No reading · not counted'), findsOneWidget);
      expect(find.textContaining('No differences'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scenario in [
    'previous',
    'global',
    'pending',
    'malformed',
    'expired',
    'disabled',
    'memory',
    'disk',
  ]) {
    testWidgets('DNS pool evidence follows the active service $scenario', (
      tester,
    ) async {
      final sample = _fixture(
        previous: scenario == 'previous',
        pending: scenario == 'pending',
      );
      if (scenario == 'global') sample.draft.switchScope(true);
      sample.readback['live']['dns'] = {'enable': scenario != 'disabled'};
      sample.readback['fakeIpPools'] = {
        'ipv4': scenario == 'malformed'
            ? 'PRIVATE_MARKER'
            : scenario == 'disk'
            ? 'disk'
            : 'memory',
        'ipv6': scenario == 'disk' ? 'inactive' : 'absent',
      };
      await mountTools(
        tester,
        width: 320,
        scale: 1.3,
        blue: true,
        dark: scenario == 'disk',
        page: RuntimeView(preview: sample),
      );
      await _openDns(tester, global: scenario == 'global');
      if (scenario == 'expired') {
        expect(find.textContaining('Fake-IP · IPv4'), findsOneWidget);
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
      }
      if (scenario == 'memory' || scenario == 'disk') {
        expect(
          find.textContaining(
            scenario == 'disk' ? 'IPv4 磁盘 · IPv6 未启用' : 'IPv4 内存 · IPv6 未建池',
          ),
          findsOneWidget,
        );
        await captureAudit(tester, 'dns-$scenario');
      } else {
        expect(find.textContaining('Fake-IP · IPv4'), findsNothing);
      }
      if (scenario == 'expired') {
        expect(find.textContaining('VPN IPv6 · 未核实'), findsOneWidget);
        expect(find.textContaining('VPN IPv6 · 已接管'), findsNothing);
      }
      expect(
        find.textContaining('PRIVATE_MARKER', skipOffstage: false),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('connection info withdraws the reading after expiry', (
    tester,
  ) async {
    await mountTools(
      tester,
      width: 320,
      scale: 1.3,
      page: RuntimeView(preview: _fixture()),
    );
    await _connectionInfo(tester);
    expect(find.textContaining('可查看部分正在使用的设置'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.textContaining('11:30:45'), findsNothing);
    expect(find.textContaining('可查看部分正在使用的设置'), findsNothing);
    expect(find.text('连接已变化，请刷新。'), findsOneWidget);
    await _tap(tester, '关闭');
    expect(tester.takeException(), isNull);
  });

  for (final scenario in ['previous', 'missing', 'malformed', 'expired']) {
    testWidgets('independent listeners withhold unpaired status $scenario', (
      tester,
    ) async {
      final sample = _fixture(previous: scenario == 'previous');
      if (scenario == 'missing') sample.readback.remove('inboundStarted');
      if (scenario == 'malformed') {
        sample.readback['inboundStarted'] = [true, 'TEST_PRIVATE'];
      }
      await mountTools(tester, page: RuntimeView(preview: sample));
      await _tap(tester, '端口与监听');
      if (scenario == 'expired') {
        expect(find.textContaining('内核已启动'), findsOneWidget);
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('启动未核实'), findsNWidgets(2));
      expect(
        find.textContaining('TEST_PRIVATE', skipOffstage: false),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    'previous',
    'dirty',
    'global',
    'expired',
    'malformed',
  ]) {
    testWidgets('service receipts stay paired $scenario', (tester) async {
      final sample = _fixture(
        morePorts: true,
        previous: scenario == 'previous',
        pending: scenario == 'dirty',
      );
      if (scenario == 'global') sample.draft.switchScope(true);
      if (scenario == 'malformed') {
        sample.readback['tunnelStarted'] = [true];
        sample.readback['controllerStarted'] = 'TEST_PRIVATE';
        sample.readback.remove('legacyStarted');
        sample.readback.remove('dnsListenerStarted');
      }
      await mountTools(tester, page: RuntimeView(preview: sample));
      await _tap(tester, '端口与监听');
      if (scenario == 'expired') {
        expect(find.text('内核已启动'), findsNWidgets(5));
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
      }
      expect(find.text('启动未核实'), findsNWidgets(7));
      expect(
        find.textContaining('TEST_PRIVATE', skipOffstage: false),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('DNS port zero does not advertise a public listener', (
    tester,
  ) async {
    final sample = _fixture(morePorts: true, dnsListen: '127.0.0.1:0');
    await mountTools(tester, page: RuntimeView(preview: sample));
    await _tap(tester, '端口与监听');
    expect(find.text('DNS 监听'), findsNothing);
    expect(find.text('内核已启动'), findsNWidgets(4));
  });

  for (final width in [320.0, 384.0]) {
    for (final dark in [false, true]) {
      for (final blue in [false, true]) {
        final label =
            '${blue ? 'blue' : 'gray'}-${dark ? 'dark' : 'light'}-${width.toInt()}';
        testWidgets('runtime tasks, IPv6, Android receipt and ports $label', (
          tester,
        ) async {
          final sample = _fixture(morePorts: true);
          await mountTools(
            tester,
            width: width,
            scale: width == 320 ? 1.3 : 1.0,
            dark: dark,
            blue: blue,
            page: RuntimeView(preview: sample),
          );
          await captureAudit(tester, label);
          await _connectionInfo(tester);
          await _tap(tester, '关闭');
          await _openDns(tester);
          expect(find.textContaining('VPN IPv6 · 已接管'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await _tap(tester, 'Android VPN');
          expect(find.textContaining('TUN 设置 · MTU 1400'), findsOneWidget);
          expect(
            find.textContaining('Android 预计接口 · MTU 9000'),
            findsOneWidget,
          );
          expect(find.textContaining('未附加 · 检测到关联用户'), findsOneWidget);
          if (label == 'gray-dark-384') await captureAudit(tester, 'vpn');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await _tap(tester, '端口与监听');
          await tester.ensureVisible(find.textContaining('仅本机'));
          await tester.pumpAndSettle();
          expect(find.text('#1  SOCKS · 内核已启动'), findsOneWidget);
          expect(find.text('#2  混合 · 内核未启动'), findsOneWidget);
          expect(find.textContaining('沿用全局认证设置'), findsOneWidget);
          expect(find.textContaining('已关闭账号认证'), findsOneWidget);
          await captureAudit(tester, 'listeners-$label');
          await tester.ensureVisible(find.text('转发 #2'));
          await tester.pumpAndSettle();
          expect(find.text('内核已启动'), findsNWidgets(5));
          expect(find.text('内核未启动'), findsNWidgets(2));
          expect(find.text('DNS 监听'), findsOneWidget);
          expect(find.textContaining('127.0.0.1:1053'), findsNothing);
          await captureAudit(tester, 'services-$label');
          expect(find.textContaining('未指定地址，可能对外开放'), findsOneWidget);
          expect(
            find.textContaining('TEST_PRIVATE', skipOffstage: false),
            findsNothing,
          );
          await _tap(tester, '关闭');
          await _tap(tester, '全部设置');
          expect(find.text('常用'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('DNS'), findsOneWidget);
          expect(sample.draft.dirty, isFalse);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
