import 'dart:convert';

import 'package:fl_clash/core/command_outcome.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.follow.clash/service');
  final service = Service();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('init transport null remains unconfirmed', () async {
    final result = await service.init();

    expect(result, isNull);
    expect(
      CoreCommandOutcome.fromInvoke(result),
      CoreCommandOutcome.unconfirmed,
    );
  });

  test('syncState transport null remains unconfirmed', () async {
    const state = SharedState(
      stopTip: '',
      startTip: '',
      currentProfileName: '',
      stopText: '',
      onlyStatisticsProxy: false,
    );

    final result = await service.syncState(state);

    expect(result, isNull);
    expect(
      CoreCommandOutcome.fromInvoke(result),
      CoreCommandOutcome.unconfirmed,
    );
  });

  const fence = SettingsFence(
    sessionId: 7,
    state: 'RUNNING',
    epoch: 'session:1',
    configRevision: 'config-a',
  );

  test('settings reads never use the cached startup snapshot', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getSessionSnapshot') return fence.toJson();
          if (call.method == 'freshSettingsFence') return null;
          throw MissingPluginException();
        });
    expect(await service.getSessionSnapshot(), fence.toJson());
    expect(await service.freshSettingsFence(), isNull);
    final result = await service.conditionalSettingsWrite(fence, 'sync', '{}');
    expect(result.message, isNotEmpty);
    expect(result.fence, isNull);
  });

  test('settings forward the original fence and require a complete reply', () async {
    MethodCall? captured;
    var reply = jsonEncode({'fence': fence, 'message': ''});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          captured = call;
          return reply;
        });
    expect(await service.freshSettingsFence(), fence);
    expect(captured?.method, 'freshSettingsFence');
    final write = await service.conditionalSettingsWrite(
      fence,
      'setupConfig',
      '{}',
      stagedName: 'candidate',
      expectedSha256: 'new',
      currentSha256: 'old',
    );
    expect(write.fence, fence);
    expect(captured?.method, 'conditionalSettingsWrite');
    expect(jsonDecode(captured!.arguments as String), {
      'expected': fence.toJson(),
      'operation': 'setupConfig',
      'data': '{}',
      'stagedName': 'candidate',
      'expectedSha256': 'new',
      'currentSha256': 'old',
    });
    reply = '{"message":""}';
    final incomplete = await service.conditionalSettingsWrite(fence, 'sync', '{}');
    expect(incomplete.message, isNotEmpty);
    expect(incomplete.fence, isNull);
  });

  test('profile receipts carry the owner and distinguish degraded success', () async {
    const stopped = SettingsFence(
      sessionId: 0,
      state: 'STOPPED',
      epoch: 'remote:2:3',
      configRevision: 'candidate-b',
    );
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          captured = call;
          if (call.method == 'freshSettingsFence') {
            return jsonEncode({
              'fence': stopped,
              'listenerFailureRevision': stopped.configRevision,
            });
          }
          return jsonEncode({
            'fence': fence,
            'message': '',
            'stage': 'applied',
            'rollback': 'none',
            'degraded': true,
          });
        });
    final retry = await service.freshSettingsFence();
    expect(retry?.listenerFailureRevision, stopped.configRevision);
    expect(retry?.toJson(), stopped.toJson());
    final receipt = await service.conditionalSettingsWrite(
      retry!,
      'profileFallback',
      '{}',
      profileId: 12,
      profileOwner: 'owner-a',
    );
    expect(jsonDecode(captured!.arguments as String), {
      'expected': stopped.toJson(),
      'operation': 'profileFallback',
      'data': '{}',
      'profileId': 12,
      'profileOwner': 'owner-a',
    });
    expect(receipt.stage, 'applied');
    expect(receipt.rollback, 'none');
    expect(receipt.degraded, isTrue);
  });

  test('shutdown transport null fails closed', () async {
    expect(await service.shutdown(), isFalse);
  });

  test('smart pause sends independent application and network lists', () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          captured = call;
          return true;
        });
    expect(
      await service.updateSmartPauseConfig(
        enabled: true,
        trustedNetworks: const [],
        triggerApplications: const ['app.a', 'app.b'],
        closeConnections: true,
      ),
      isTrue,
    );
    expect(captured?.method, 'updateSmartPauseConfig');
    expect(captured?.arguments, {
      'enabled': true,
      'trustedNetworks': <String>[],
      'triggerApplications': ['app.a', 'app.b'],
      'closeConnections': true,
    });
  });

  test('missing usage permission response is not treated as granted', () async {
    expect(await service.hasUsageAccess(), isFalse);
    expect(await service.openUsageAccessSettings(), isFalse);
  });
}
