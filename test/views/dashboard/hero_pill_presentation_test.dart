import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/views/dashboard/widgets/surge_dashboard_hero.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppLocalizations labels;
  setUpAll(() async {
    labels = await AppLocalizations.load(const Locale('zh', 'CN'));
  });

  ({String label, bool pulse}) pill({
    bool active = false,
    bool paused = false,
    bool failed = false,
    bool connecting = false,
    String? transition,
    bool preview = true,
  }) => heroPillPresentation(
    labels: labels,
    active: active,
    paused: paused,
    failed: failed,
    connecting: connecting,
    loading: transition != null || connecting,
    buttonLabel: transition ?? labels.starting,
    preview: preview,
  );

  test('a confirmed session cannot end the start presentation early', () {
    const starting = (label: '启动中', pulse: true);
    expect(pill(), (label: labels.disconnected, pulse: false));
    expect(pill(transition: labels.starting), starting);
    expect(pill(connecting: true), starting);
    expect(pill(active: true, connecting: true), starting);
    expect(pill(active: true, transition: labels.starting), starting);
    expect(pill(active: true), (label: labels.connected, pulse: false));
  });

  test('failure suppresses the pending pulse until reconnecting', () {
    for (final active in [false, true]) {
      expect(pill(active: active, failed: true, connecting: true), (
        label: labels.disconnected,
        pulse: false,
      ));
      expect(pill(active: active, connecting: true), (
        label: labels.starting,
        pulse: true,
      ));
    }
  });

  test('stop, auto-pause and resume honor the route mark priority', () {
    for (final active in [false, true]) {
      expect(pill(active: active, transition: labels.stopping), (
        label: labels.stopping,
        pulse: true,
      ));
    }
    expect(pill(active: true, transition: labels.pausing), (
      label: labels.pausing,
      pulse: true,
    ));
    expect(pill(paused: true, failed: true, transition: labels.pausing), (
      label: labels.smartStopped,
      pulse: false,
    ));
    expect(pill(paused: true, transition: labels.resuming), (
      label: labels.smartStopped,
      pulse: false,
    ));
    expect(pill(active: true, transition: labels.resuming), (
      label: labels.resuming,
      pulse: true,
    ));
  });

  test(
    'outside the profile experiment the original labels and pulse remain',
    () {
      expect(pill(preview: false, connecting: true), (
        label: labels.disconnected,
        pulse: true,
      ));
      expect(pill(preview: false, active: true, transition: labels.starting), (
        label: labels.connected,
        pulse: false,
      ));
      expect(pill(preview: false, paused: true), (
        label: labels.smartStopped,
        pulse: false,
      ));
    },
  );
}
