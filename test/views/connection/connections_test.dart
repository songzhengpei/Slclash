import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/views/connection/connections.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'disconnect action cannot survive cancellation or a change of ownership',
    () {
      const selected = (lifecycle: 1, profile: 7, scope: '7/a', epoch: 2);
      bool allowed(
        ConnectionSession current, {
        bool active = true,
        bool? confirmed = true,
      }) => mayDisconnectAll(
        selected: selected,
        current: current,
        active: active,
        confirmed: confirmed,
      );
      expect(allowed(selected), isTrue);
      expect(allowed(selected, active: false), isFalse);
      expect(allowed(selected, confirmed: null), isFalse);
      expect(allowed(selected, confirmed: false), isFalse);
      expect(
        allowed((lifecycle: 2, profile: 7, scope: '7/a', epoch: 2)),
        isFalse,
      );
      expect(
        allowed((lifecycle: 1, profile: 7, scope: '7/b', epoch: 2)),
        isFalse,
      );
      expect(
        allowed((lifecycle: 1, profile: 8, scope: '8/a', epoch: 2)),
        isFalse,
      );
      expect(
        allowed((lifecycle: 1, profile: 7, scope: '7/a', epoch: 4)),
        isFalse,
      );
    },
  );
  group('shouldRefreshConnectionsView', () {
    test('refreshes when desktop connections page is active', () {
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: true,
          isSuspended: false,
          currentPageLabel: PageLabel.connections,
          isMobileView: false,
        ),
        true,
      );
    });

    test(
      'refreshes when mobile tools secondary connections view is mounted',
      () {
        expect(
          shouldRefreshConnectionsView(
            appForeground: true,
            isStart: true,
            isSuspended: false,
            currentPageLabel: PageLabel.tools,
            isMobileView: true,
          ),
          true,
        );
      },
    );

    test('does not refresh inactive or stopped states', () {
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: true,
          isSuspended: false,
          currentPageLabel: PageLabel.tools,
          isMobileView: false,
        ),
        false,
      );
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: false,
          isSuspended: false,
          currentPageLabel: PageLabel.connections,
          isMobileView: true,
        ),
        false,
      );
      expect(
        shouldRefreshConnectionsView(
          appForeground: true,
          isStart: true,
          isSuspended: true,
          currentPageLabel: PageLabel.connections,
          isMobileView: true,
        ),
        false,
      );
    });
  });
}
