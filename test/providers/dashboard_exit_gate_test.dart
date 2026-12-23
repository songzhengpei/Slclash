import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/state.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/dashboard_modules.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await preferences.isInit;
  });

  for (final enabled in [false, true]) {
    test(
      'exit check waits for saved modules and follows exit=$enabled',
      () async {
        await preferences.setString(
          'dashboard.modules.v4',
          enabled ? '["exit"]' : '[]',
        );
        final container = ProviderContainer(
          overrides: [
            initProvider.overrideWithValue(true),
            checkIpNumProvider.overrideWithBuild((_, _) => 7),
            // Deliberately contradict the saved module preference.
            dashboardStateProvider.overrideWithValue(
              DashboardState(
                dashboardWidgets: [
                  if (!enabled) DashboardWidget.networkDetection,
                ],
                contentWidth: 384,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final gates = <bool>[];
        final subscription = container.listen(
          checkIpProvider,
          (_, next) => gates.add(next.c),
          fireImmediately: true,
        );
        expect(container.read(dashboardModulesReadyProvider), isFalse);
        expect(gates, [false]);
        await container.pump();
        expect(container.read(dashboardModulesReadyProvider), isTrue);
        expect(gates, [false, if (enabled) true]);
        expect(subscription.read().a, isTrue);
        expect(subscription.read().b, 7);

        final modules = container.read(dashboardModulesProvider.notifier);
        expect(
          await modules.save([if (!enabled) DashboardModule.exit]),
          isTrue,
        );
        await container.pump();
        expect(gates, [false, if (enabled) true, !enabled]);
      },
    );
  }
}
