import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/node_delay_badge.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_control_dock.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_link_path.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_signal.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_living_surface.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/views/proxies/common.dart' as proxy_common;
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';

import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'hero_session_panel.dart';
part 'hero_selectors.dart';
part 'hero_node_sheet.dart';

enum HeroAction { start, stop, pause }

enum HeroSession {
  idle,
  starting,
  active,
  stopping,
  pausing,
  paused,
  resuming,
  failed;

  static HeroSession resolve({
    required bool active,
    required bool paused,
    required bool resuming,
    required bool failed,
    HeroAction? action,
  }) {
    if (action == HeroAction.stop) return stopping;
    if (resuming) return HeroSession.resuming;
    if (action == HeroAction.pause) return pausing;
    if (paused && !active) return HeroSession.paused;
    if (action != null) return starting;
    if (active) return HeroSession.active;
    return failed ? HeroSession.failed : idle;
  }

  HeroLinkState get mark => switch (this) {
    idle => HeroLinkState.idle,
    active => HeroLinkState.active,
    paused => HeroLinkState.paused,
    failed => HeroLinkState.failed,
    _ => HeroLinkState.changing,
  };

  bool get busy => mark == HeroLinkState.changing;

  String button(AppLocalizations labels, bool zh) => switch (this) {
    pausing => zh ? '暂停' : 'Pause',
    active || stopping => zh ? '停止' : labels.stop,
    paused || resuming => labels.resume,
    failed => zh ? '重试' : 'Retry',
    idle || starting => labels.start,
  };

  String status(AppLocalizations labels, bool zh) => switch (this) {
    idle => zh ? '未连接' : labels.disconnected,
    active => labels.connected,
    paused => zh ? '智能暂停' : 'Paused',
    failed => zh ? '连接失败' : 'Failed',
    starting => labels.starting,
    stopping => labels.stopping,
    pausing => labels.pausing,
    resuming => labels.resuming,
  };
}

/// Core can preload without any VPN request. Only a failed connection during
/// this start is relevant, and only while the lifecycle intent still owns it.
class HeroStartAttempt {
  bool _connecting = false;
  bool _failed = false;

  void observe(CoreStatus status) {
    _failed = _connecting && status == CoreStatus.disconnected;
    _connecting = status == CoreStatus.connecting;
  }

  bool failed({
    required bool current,
    required bool active,
    required bool paused,
  }) => current && _failed && !active && !paused;
}

/// The command may finish while native reconciliation is still pending.
/// Keep the existing action visible until a matching snapshot arrives. The
/// timeout only unlocks the UI, never infers that a command succeeded.
Future<void> waitForHeroSnapshot(
  ProviderContainer container, {
  required bool starting,
}) async {
  bool settled() =>
      container.read(isStartProvider) == starting ||
      (starting && container.read(isSmartStoppedProvider));
  if (settled()) return;

  final ready = Completer<void>();
  void check(bool? _, bool _) {
    if (!ready.isCompleted && settled()) ready.complete();
  }

  final active = container.listen(isStartProvider, check);
  final paused = container.listen(isSmartStoppedProvider, check);
  try {
    await ready.future.timeout(
      const Duration(milliseconds: 250),
      onTimeout: () {},
    );
  } finally {
    active.close();
    paused.close();
  }
}

class SurgeDashboardHero extends ConsumerStatefulWidget {
  const SurgeDashboardHero({super.key, required this.layout});

  final DashboardResponsiveLayout layout;

  @override
  ConsumerState<SurgeDashboardHero> createState() => _SurgeDashboardHeroState();
}

class _SurgeDashboardHeroState extends ConsumerState<SurgeDashboardHero> {
  Timer? _failureTimer;
  bool _showFailure = false;
  HeroAction? _transitionKind;
  HeroStartAttempt? _attempt;
  @override
  void dispose() {
    if (NavigationTrace.enabled) {
      NavigationTrace.dashboardHeroMounted = false;
      NavigationTrace.dashboardSheenRepeating = false;
    }
    _failureTimer?.cancel();
    super.dispose();
  }

  void _handleSwitchStart(WidgetRef ref) {
    final nextIsStart = !ref.read(isStartProvider);
    if (_transitionKind != null) return;
    _clearFailure();
    _attempt = nextIsStart ? HeroStartAttempt() : null;
    setState(
      () => _transitionKind = nextIsStart ? HeroAction.start : HeroAction.stop,
    );
    unawaited(() async {
      final setup = globalState.container.read(setupActionProvider.notifier);
      final request = setup.updateStatus(nextIsStart);
      final generation = setup.lifecycleGeneration;
      try {
        await request;
        if (mounted &&
            setup.isCurrentLifecycle(generation) &&
            _attempt?._failed != true) {
          _attempt = null;
          await waitForHeroSnapshot(
            globalState.container,
            starting: nextIsStart,
          );
        }
      } finally {
        if (mounted) {
          final active = ref.read(isStartProvider);
          final paused = ref.read(isSmartStoppedProvider);
          if (_attempt?.failed(
                current: setup.isCurrentLifecycle(generation),
                active: active,
                paused: paused,
              ) ==
              true) {
            _reportFailure();
          }
          _attempt = null;
          setState(() => _transitionKind = null);
        }
      }
    }());
  }

  void _clearFailure() {
    _failureTimer?.cancel();
    if (_showFailure) setState(() => _showFailure = false);
  }

  void _reportFailure() {
    _failureTimer?.cancel();
    setState(() => _showFailure = true);
    _failureTimer = Timer(const Duration(seconds: 15), _clearFailure);
  }

  Future<void> _handleChangeMode(Mode mode, WidgetRef ref) =>
      ref.read(setupActionProvider.notifier).changeMode(mode);

  @override
  Widget build(BuildContext context) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotBuild('dashboard_hero');
      NavigationTrace.dashboardHeroMounted = true;
      NavigationTrace.dashboardSheenRepeating = false;
    }
    final isStart = ref.watch(isStartProvider);
    final isSmartResuming = ref.watch(isSmartResumingProvider);
    final isSmartStopped = ref.watch(isSmartStoppedProvider);
    final isSmartPaused = isSmartStopped && !isStart;
    final mode = ref.watch(effectiveModeProvider);
    final session = HeroSession.resolve(
      active: isStart,
      paused: isSmartPaused,
      resuming: isSmartResuming,
      failed: _showFailure,
      action: _transitionKind,
    );
    final currentProfile = ref.watch(currentProfileProvider);
    final profileLabel =
        currentProfile?.realLabel.takeFirstValid(['SlClash']) ?? 'SlClash';
    ref.listen(isStartProvider, (previous, next) {
      if (next) _clearFailure();
      // Visible providers can publish an intermediate RUNNING/PAUSED snapshot
      // before updateStatus has finished reconciling the native transition.
      // Keep the action disabled until _handleSwitchStart's Future completes;
      // otherwise the button can change meaning underneath a rapid second tap.
    });

    ref.listen(isSmartStoppedProvider, (previous, next) {
      if (next) _clearFailure();
      // Auto smart-stop triggered during start transition → "暂停中"
      if (next && previous == false && _transitionKind == HeroAction.start) {
        if (mounted) setState(() => _transitionKind = HeroAction.pause);
      }
    });

    ref.listen(isSmartResumingProvider, (previous, next) {
      if (next) _clearFailure();
    });
    ref.listen(coreStatusProvider, (previous, next) {
      _attempt?.observe(next);
      if (next != CoreStatus.disconnected) _clearFailure();
    });

    final panel = HeroSessionPanel(
      session: session,
      layout: widget.layout,
      profileLabel: profileLabel,
      currentProfileId: currentProfile?.id,
      mode: mode,
      onChangeMode: (value) => _handleChangeMode(value, ref),
      onAction: () {
        if (session == HeroSession.paused) {
          ref.read(smartAutoStopManagerProvider.notifier).resumeNow();
        } else {
          _handleSwitchStart(ref);
        }
      },
    );
    return TickerMode(
      enabled:
          ref.watch(appForegroundProvider) &&
          ref.watch(
            currentPageLabelProvider.select(
              (page) => page == PageLabel.dashboard,
            ),
          ),
      child: panel,
    );
  }
}
