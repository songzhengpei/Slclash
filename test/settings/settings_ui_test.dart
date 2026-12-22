import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/services/settings/settings_apply_queue.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget child, {Locale locale = const Locale('en')}) {
  final textTheme = buildSlclashTextTheme();
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    theme: ThemeData(
      textTheme: textTheme,
      extensions: [
        SurgeTheme.light(),
        SurgeTypography.fromTextTheme(textTheme),
      ],
    ),
    home: Scaffold(body: child),
  );
}

class StatusStub extends SettingsApply {
  StatusStub(this.initial);
  final SettingsApplyStatus initial;
  int retries = 0;
  void publish(SettingsApplyStatus next) {
    state = next;
  }

  @override
  SettingsApplyStatus build() => initial;
  @override
  void retry() {
    retries++;
  }
}

void main() {
  for (final zh in [true, false]) {
    testWidgets('scoped notifications deduplicate only replayed edits, zh=$zh', (
      tester,
    ) async {
      final stub = StatusStub(
        const SettingsApplyStatus(SettingsApplyPhase.idle),
      );
      final messages = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsApplyProvider.overrideWith(() => stub),
            initProvider.overrideWithBuild((ref, _) => true),
          ],
          child: app(
            SettingsApplyFeedback(
              onMessage: (message, _) => messages.add(message),
              child: const SizedBox(),
            ),
            locale: Locale(zh ? 'zh' : 'en'),
          ),
        ),
      );
      const initial = Config(
        currentProfileId: 1,
        themeProps: defaultThemeProps,
      );
      var config = initial;
      final queue = SettingsApplyQueue(
        baseline: initial,
        read: () => config,
        canApply: () => false,
        apply: (_, _, _) async {},
        restorePreferences: (_) async {},
        onStatus: stub.publish,
      );
      addTearDown(queue.dispose);
      void edit(Config next) {
        final previous = config;
        config = next;
        queue.change(previous, next);
        queue.sessionChanged();
      }

      edit(
        config.copyWith(
          configOverrides: config.configOverrides.setField(
            'ipv6',
            true,
            scope: '1:a',
          ),
        ),
      );
      edit(
        config.copyWith(
          configOverrides: config.configOverrides.setField('allow-lan', true),
        ),
      );
      edit(
        config.copyWith(
          configOverrides: config.configOverrides.setField('allow-lan', false),
        ),
      );
      edit(config.copyWith.vpnProps(enable: false));
      edit(initial);
      expect(
        messages,
        zh
            ? [
                '已保存至当前订阅，启动后生效',
                '已保存为全局覆写（所有订阅），启动后生效',
                '已保存为全局覆写（所有订阅），启动后生效',
                '本机设置已保存，启动后生效',
                '设置已保存，下次启动或恢复时生效',
              ]
            : [
                'Saved to current profile; applies on start',
                'Saved globally for all profiles; applies on start',
                'Saved globally for all profiles; applies on start',
                'Device settings saved; applies on start',
                'Saved; applies on next start or resume',
              ],
      );
      messages.clear();
      for (final scope in [...SettingsEditScope.values, null]) {
        stub.publish(
          SettingsApplyStatus(SettingsApplyPhase.applying, scope: scope),
        );
        stub.publish(
          SettingsApplyStatus(
            SettingsApplyPhase.applying,
            scope: scope,
            reconnect: true,
          ),
        );
        stub.publish(
          SettingsApplyStatus(SettingsApplyPhase.applied, scope: scope),
        );
      }
      expect(
        messages,
        zh
            ? [
                '正在应用至当前订阅，VPN 将短暂重连',
                '仅对当前订阅生效',
                '正在应用全局覆写，VPN 将短暂重连',
                '已作为全局覆写生效（所有订阅）',
                '正在应用本机设置，VPN 将短暂重连',
                '本机设置已生效',
                '正在应用设置，VPN 将短暂重连',
                '设置已生效',
              ]
            : [
                'Applying to current profile; VPN will briefly reconnect',
                'Applied to current profile only',
                'Applying globally to all profiles; VPN will briefly reconnect',
                'Applied globally to all profiles',
                'Applying device settings; VPN will briefly reconnect',
                'Device settings applied',
                'Applying settings; VPN will briefly reconnect',
                'Settings applied',
              ],
      );
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  for (final retry in [false, true]) {
    testWidgets('failure dialog shares About styling and returns $retry', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => const Size(400, 800)),
          ],
          child: app(
            Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<bool>(
                    context: context,
                    builder: (_) => const SettingsApplyFailureDialog(
                      message: 'Native recovery failed',
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(SurgeDialogActionRow), findsOneWidget);
      expect(find.byType(InputDecorator), findsOneWidget);
      expect(find.text('Native recovery failed'), findsOneWidget);
      await tester.tap(find.text(retry ? 'Retry' : 'Close'));
      await tester.pumpAndSettle();
      expect(result, retry);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'feedback uses notifications, leaves page unchanged, and exposes retry',
    (tester) async {
      final stub = StatusStub(
        const SettingsApplyStatus(SettingsApplyPhase.idle),
      );
      final messages = <String>[];
      VoidCallback? retry;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsApplyProvider.overrideWith(() => stub),
            initProvider.overrideWithBuild((ref, _) => true),
          ],
          child: app(
            SettingsApplyFeedback(
              onMessage: (message, action) {
                messages.add(message);
                retry = action;
              },
              child: const Text('Page content'),
            ),
          ),
        ),
      );
      stub.publish(const SettingsApplyStatus(SettingsApplyPhase.applied));
      await tester.pump();
      expect(messages.last, 'Settings applied');
      expect(find.text('Settings applied'), findsNothing);
      expect(find.text('Page content'), findsOneWidget);
      stub.publish(
        const SettingsApplyStatus(
          SettingsApplyPhase.failed,
          error: 'restore failed: native unavailable',
        ),
      );
      await tester.pump();
      expect(messages.last, contains('restore failed'));
      retry!();
      expect(stub.retries, 1);
      stub.publish(
        const SettingsApplyStatus(SettingsApplyPhase.applying, reconnect: true),
      );
      await tester.pump();
      expect(messages.last, contains('briefly reconnect'));
    },
  );
}
