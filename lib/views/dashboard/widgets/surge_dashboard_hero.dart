import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/selection_check.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/dashboard_layout.dart';
import 'package:fl_clash/views/dashboard/dashboard_surface.dart';
import 'package:fl_clash/views/dashboard/hero_contrast.dart';
import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:fl_clash/views/dashboard/node_delay_badge.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_control_dock.dart';
import 'package:fl_clash/views/dashboard/widgets/hero_living_surface.dart';
import 'package:fl_clash/views/proxies/card.dart' show CompactProxyName;
import 'package:fl_clash/views/proxies/common.dart' as proxy_common;
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/dashboard_control_finish.dart';
import 'package:flutter/material.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _heroFillDuration = SurgeMotion.heroFill;
const _statusLightPulseDuration = SurgeMotion.statusLightPulse;

bool heroOutboundFillActive({
  required bool isStart,
  required bool isSmartStopped,
}) {
  return isStart || isSmartStopped;
}

/// Smart pause shares the flatter dynamic-color treatment so its warm state
/// does not gain an extra static-theme gradient.
bool heroUsesDynamicSurfaceTreatment({
  required bool dynamicColor,
  required bool isSmartPaused,
}) {
  return dynamicColor || isSmartPaused;
}

/// True only when the active-fill color actually changed. First mount with
/// begin == end is a visual no-op and must not start the 1500ms ticker.
bool heroActiveFillShouldAnimate({
  required Color? previous,
  required Color next,
}) {
  return previous != null && previous != next;
}

/// Status-light pulse / connecting chrome. PAUSED must not pulse even if
/// Core is attaching or a leftover connecting timer is still true.
bool heroConnectingPulseActive({
  required bool isSmartStopped,
  required CoreStatus coreStatus,
  required bool showConnecting,
}) {
  return !isSmartStopped &&
      (coreStatus == CoreStatus.connecting || showConnecting);
}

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
    starting => labels.starting,
    stopping => labels.stopping,
    pausing => labels.pausing,
    resuming => labels.resuming,
    active => zh ? '停止' : labels.stop,
    paused => labels.resume,
    failed => zh ? '重试' : 'Retry',
    idle => labels.start,
  };

  String status(AppLocalizations labels, bool zh) => switch (this) {
    idle => zh ? '未连接' : labels.disconnected,
    active => labels.connected,
    paused => zh ? '智能暂停' : 'Paused',
    failed => zh ? '连接失败' : 'Failed',
    _ => button(labels, zh),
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
  const SurgeDashboardHero({
    super.key,
    required this.layout,
    this.allocatedHeight,
  });

  final DashboardResponsiveLayout layout;
  final double? allocatedHeight;

  @override
  ConsumerState<SurgeDashboardHero> createState() => _SurgeDashboardHeroState();
}

class _SurgeDashboardHeroState extends ConsumerState<SurgeDashboardHero>
    with TickerProviderStateMixin {
  Timer? _failureTimer;
  Timer? _connectingTimer;
  bool _showFailure = false;
  bool _showConnecting = false;
  HeroAction? _transitionKind;
  HeroStartAttempt? _attempt;
  late final AnimationController _fillController;
  late final AnimationController _sheenController;
  late final Animation<double> _fillAnimation;

  @override
  void initState() {
    super.initState();
    final isStart = ref.read(isStartProvider);
    final isSmartStopped = ref.read(isSmartStoppedProvider);
    _fillController = AnimationController(
      vsync: this,
      duration: _heroFillDuration,
      value:
          heroOutboundFillActive(
            isStart: isStart,
            isSmartStopped: isSmartStopped,
          )
          ? 1
          : 0,
    );
    _fillAnimation = CurvedAnimation(
      parent: _fillController,
      curve: Curves.easeInOutCubic,
    );
    _sheenController = AnimationController(
      vsync: this,
      duration: SurgeMotion.heroSheen,
    );
  }

  @override
  void dispose() {
    if (NavigationTrace.enabled) {
      NavigationTrace.dashboardHeroMounted = false;
      NavigationTrace.dashboardSheenRepeating = false;
    }
    _failureTimer?.cancel();
    _connectingTimer?.cancel();
    _fillController.dispose();
    _sheenController.dispose();
    super.dispose();
  }

  void _handleSwitchStart(WidgetRef ref) {
    final nextIsStart = !ref.read(isStartProvider);
    if (_transitionKind != null) return;
    if (heroIdentityEnabled) {
      _clearFailure();
      _attempt = nextIsStart ? HeroStartAttempt() : null;
    } else {
      _sheenController.repeat();
      if (nextIsStart) _startConnectingAnimation();
    }
    setState(
      () => _transitionKind = nextIsStart ? HeroAction.start : HeroAction.stop,
    );
    _syncOutboundFill(isStart: nextIsStart, isSmartStopped: false);
    unawaited(() async {
      final setup = globalState.container.read(setupActionProvider.notifier);
      final request = setup.updateStatus(nextIsStart);
      final generation = setup.lifecycleGeneration;
      try {
        await request;
        if (heroIdentityEnabled &&
            mounted &&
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
          if (heroIdentityEnabled) {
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
            _syncOutboundFill(isStart: active, isSmartStopped: paused);
          }
          setState(() => _transitionKind = null);
          _sheenController.stop();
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

  void _handleChangeMode(Mode mode, WidgetRef ref) {
    ref.read(setupActionProvider.notifier).changeMode(mode);
  }

  void _syncOutboundFill({
    required bool isStart,
    required bool isSmartStopped,
  }) {
    final filled = heroOutboundFillActive(
      isStart: isStart,
      isSmartStopped: isSmartStopped,
    );
    if (heroIdentityEnabled) return;
    if (filled) {
      _fillController.forward();
    } else {
      _fillController.reverse();
    }
  }

  void _startConnectingAnimation() {
    _connectingTimer?.cancel();
    if (mounted) {
      setState(() => _showConnecting = true);
    }
    _connectingTimer = Timer(_heroFillDuration, () {
      if (mounted) {
        setState(() => _showConnecting = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (NavigationTrace.enabled) {
      NavigationTrace.noteHotspotBuild('dashboard_hero');
      NavigationTrace.dashboardHeroMounted = true;
      NavigationTrace.dashboardSheenRepeating = _sheenController.isAnimating;
    }
    final appLocalizations = context.appLocalizations;
    final isStart = ref.watch(isStartProvider);
    final isSmartResuming = ref.watch(isSmartResumingProvider);
    final isSmartStopped = ref.watch(isSmartStoppedProvider);
    final isSmartPaused = isSmartStopped && !isStart;
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final coreStatus = ref.watch(coreStatusProvider);
    final connecting = heroConnectingPulseActive(
      isSmartStopped: isSmartStopped,
      coreStatus: coreStatus,
      showConnecting: _showConnecting,
    );
    final session = heroIdentityEnabled
        ? HeroSession.resolve(
            active: isStart,
            paused: isSmartPaused,
            resuming: isSmartResuming,
            failed: _showFailure,
            action: _transitionKind,
          )
        : null;
    final transitionStart = _transitionKind == HeroAction.start;
    final transitionStop = _transitionKind == HeroAction.stop;
    final transitionPausing = _transitionKind == HeroAction.pause;
    final buttonLabel = transitionPausing
        ? appLocalizations.pausing
        : isSmartResuming
        ? appLocalizations.resuming
        : transitionStop
        ? appLocalizations.stopping
        : (transitionStart || connecting)
        ? appLocalizations.starting
        : isSmartPaused
        ? appLocalizations.resume
        : isStart
        ? appLocalizations.stop
        : appLocalizations.start;
    final buttonLoading =
        transitionPausing ||
        isSmartResuming ||
        transitionStart ||
        transitionStop ||
        connecting;
    final dynamicColor = ref.watch(
      themeSettingProvider.select((state) => state.dynamicColor),
    );
    final currentProfile = ref.watch(currentProfileProvider);
    final profileLabel =
        currentProfile?.realLabel.takeFirstValid(['SlClash']) ?? 'SlClash';
    ref.listen(isStartProvider, (previous, next) {
      if (heroIdentityEnabled && next) _clearFailure();
      final smartStopped = ref.read(isSmartStoppedProvider);
      if (!heroIdentityEnabled || !ref.read(isSmartResumingProvider)) {
        _syncOutboundFill(isStart: next, isSmartStopped: smartStopped);
      }
      // Visible providers can publish an intermediate RUNNING/PAUSED snapshot
      // before updateStatus has finished reconciling the native transition.
      // Keep the action disabled until _handleSwitchStart's Future completes;
      // otherwise the button can change meaning underneath a rapid second tap.
    });

    ref.listen(isSmartStoppedProvider, (previous, next) {
      if (heroIdentityEnabled && next) _clearFailure();
      if (!heroIdentityEnabled || !ref.read(isSmartResumingProvider)) {
        _syncOutboundFill(
          isStart: ref.read(isStartProvider),
          isSmartStopped: next,
        );
      }
      // Auto smart-stop triggered during start transition → "暂停中"
      if (next && previous == false && _transitionKind == HeroAction.start) {
        if (!heroIdentityEnabled) _sheenController.repeat();
        if (mounted) setState(() => _transitionKind = HeroAction.pause);
      }
    });

    if (heroIdentityEnabled) {
      ref.listen(isSmartResumingProvider, (previous, next) {
        if (next) _clearFailure();
        _syncOutboundFill(
          isStart: ref.read(isStartProvider),
          isSmartStopped: next || ref.read(isSmartStoppedProvider),
        );
      });
    }
    ref.listen(coreStatusProvider, (previous, next) {
      if (heroIdentityEnabled) {
        _attempt?.observe(next);
        if (next != CoreStatus.disconnected) _clearFailure();
        return;
      }
      final isFailedStart =
          previous == CoreStatus.connecting && next == CoreStatus.disconnected;
      if (next == CoreStatus.disconnected &&
          !ref.read(isSmartStoppedProvider)) {
        _fillController.reverse();
      }
      if (next != CoreStatus.disconnected || !isFailedStart) {
        _clearFailure();
        return;
      }
      _reportFailure();
    });

    return HeroSessionPanel(
      session: session,
      layout: widget.layout,
      allocatedHeight: widget.allocatedHeight,
      profileLabel: profileLabel,
      currentProfileId: currentProfile?.id,
      mode: mode,
      dynamicColor: dynamicColor,
      fill: _fillAnimation,
      onChangeMode: (value) => _handleChangeMode(value, ref),
      onAction: () {
        if (session == HeroSession.paused ||
            (session == null && isSmartPaused)) {
          ref.read(smartAutoStopManagerProvider.notifier).resumeNow();
        } else {
          _handleSwitchStart(ref);
        }
      },
      legacy: session != null
          ? null
          : (
              core: coreStatus,
              active: isStart,
              paused: isSmartPaused,
              resuming: isSmartResuming,
              connecting: connecting,
              failed: _showFailure,
              loading: buttonLoading,
              button: buttonLabel,
              sheen: _sheenController,
            ),
    );
  }
}

typedef LegacyHeroPresentation = ({
  CoreStatus core,
  bool active,
  bool paused,
  bool resuming,
  bool connecting,
  bool failed,
  bool loading,
  String button,
  AnimationController sheen,
});

HeroLinkState _heroSurfaceState(HeroSession session) => switch (session) {
  HeroSession.active => HeroLinkState.active,
  HeroSession.paused ||
  HeroSession.pausing ||
  HeroSession.resuming => HeroLinkState.paused,
  HeroSession.failed => HeroLinkState.failed,
  HeroSession.idle ||
  HeroSession.starting ||
  HeroSession.stopping => HeroLinkState.idle,
};

class HeroSessionPanel extends StatelessWidget {
  const HeroSessionPanel({
    super.key,
    required this.session,
    required this.layout,
    required this.profileLabel,
    required this.mode,
    required this.dynamicColor,
    required this.fill,
    required this.onChangeMode,
    required this.onAction,
    this.currentProfileId,
    this.allocatedHeight,
    this.legacy,
  }) : assert((session == null) != (legacy == null));

  final HeroSession? session;
  final DashboardResponsiveLayout layout;
  final String profileLabel;
  final int? currentProfileId;
  final Mode mode;
  final bool dynamicColor;
  final double? allocatedHeight;
  final Animation<double> fill;
  final ValueChanged<Mode> onChangeMode;
  final VoidCallback onAction;
  final LegacyHeroPresentation? legacy;

  String _modeLabel(Mode mode) {
    return switch (mode) {
      Mode.rule => 'Rule',
      Mode.global => 'Global',
      Mode.direct => 'Direct',
    };
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final appLocalizations = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    if (session case final current?) {
      final surfaceState = _heroSurfaceState(current);
      final subscriptionSelector = _SubscriptionSelectorBar(
        profileLabel: profileLabel,
        currentProfileId: currentProfileId,
        legacy: null,
        layout: layout,
        surfaceState: surfaceState,
      );
      final actionButton = _SessionAction(
        label: current.button(appLocalizations, zh),
        session: current,
        onTap: onAction,
        layout: layout,
      );

      return HeroLivingSurface(
        state: surfaceState,
        borderRadius: layout.geometry(22),
        constraints: allocatedHeight == null
            ? null
            : BoxConstraints(minHeight: allocatedHeight!),
        padding: EdgeInsets.fromLTRB(
          layout.cardHorizontalPadding,
          layout.geometry(14),
          layout.cardHorizontalPadding,
          layout.geometry(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (layout.requiresReflow || layout.textScale > 1.6)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  subscriptionSelector,
                  SizedBox(height: layout.geometry(6)),
                  Align(alignment: Alignment.centerRight, child: actionButton),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: subscriptionSelector),
                  SizedBox(width: layout.geometry(12)),
                  actionButton,
                ],
              ),
            SizedBox(height: layout.geometry(8)),
            _SessionRow(
              session: current,
              surfaceState: surfaceState,
              layout: layout,
            ),
            SizedBox(height: layout.geometry(8)),
            _HeroDockSection(
              layout: layout,
              mode: mode,
              onChangeMode: onChangeMode,
            ),
          ],
        ),
      );
    }

    final isStart = legacy!.active;
    final isSmartPaused = legacy!.paused;
    final failed = legacy!.failed;
    final buttonLoading = legacy!.loading;
    final subscriptionSelector = _SubscriptionSelectorBar(
      profileLabel: profileLabel,
      currentProfileId: currentProfileId,
      legacy: legacy,
      layout: layout,
    );
    final actionButton = _HeroActionButton(
      layout: layout,
      isStart: isStart,
      isSmartPaused: isSmartPaused,
      isSmartResuming: legacy!.resuming,
      loading: buttonLoading,
      label: legacy!.button,
      sheenController: legacy!.sheen,
      onPressed: buttonLoading ? null : onAction,
    );
    final contentLayout = DashboardHeroLayoutCalculator.layoutFor(
      responsiveLayout: layout,
      availableOuterHeight: allocatedHeight ?? layout.heroNaturalHeight,
      sessionRow: false,
    );

    final modeSwitch = _ModeSwitch(
      value: mode,
      onChanged: onChangeMode,
      layout: layout,
      unified: false,
    );
    final selectors = _HeroProxySelectorBar(layout: layout);

    return Container(
      width: double.infinity,
      constraints: allocatedHeight == null
          ? null
          : BoxConstraints(minHeight: allocatedHeight!),
      padding: EdgeInsets.fromLTRB(
        layout.cardHorizontalPadding,
        layout.legacy(18),
        layout.cardHorizontalPadding,
        layout.legacy(18),
      ),
      decoration: DashboardSurface.cardDecoration(
        surge: surge,
        brightness: Theme.of(context).brightness,
        borderRadius: BorderRadius.circular(layout.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (layout.requiresReflow)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                subscriptionSelector,
                SizedBox(height: layout.legacy(8)),
                Align(alignment: Alignment.centerRight, child: actionButton),
              ],
            )
          else
            Row(
              children: [
                Expanded(child: subscriptionSelector),
                SizedBox(width: layout.geometry(12)),
                actionButton,
              ],
            ),
          SizedBox(height: contentLayout.topRowToModeGap),
          AnimatedBuilder(
            animation: fill,
            builder: (context, _) => ClipRRect(
              borderRadius: BorderRadius.circular(layout.geometry(24)),
              child: _LegacyModeCard(
                fillProgress: fill.value,
                modeLabel: '${_modeLabel(mode)} Mode',
                title: appLocalizations.outboundTraffic,
                active: isStart,
                isSmartPaused: isSmartPaused,
                dynamicColor: dynamicColor,
                connecting: legacy!.connecting,
                failed: failed,
                statusLabel: isSmartPaused
                    ? appLocalizations.smartStopped
                    : isStart
                    ? appLocalizations.connected
                    : appLocalizations.disconnected,
                height: contentLayout.modeCardHeight,
                layout: layout,
              ),
            ),
          ),
          SizedBox(height: contentLayout.controlsTopGap),
          modeSwitch,
          SizedBox(height: contentLayout.controlsGap),
          selectors,
        ],
      ),
    );
  }
}

/// The status and action both follow the same confirmed session. Network
/// transport and elapsed time are secondary facts, never evidence of a start.
class _SessionRow extends ConsumerWidget {
  const _SessionRow({
    required this.session,
    required this.surfaceState,
    required this.layout,
  });

  final HeroSession session;
  final HeroLinkState surfaceState;
  final DashboardResponsiveLayout layout;

  String _network(List<ConnectivityResult> values, bool zh) {
    if (values.contains(ConnectivityResult.satellite)) {
      return zh ? '卫星网络' : 'Satellite';
    }
    if (values.contains(ConnectivityResult.ethernet)) {
      return zh ? '以太网' : 'Ethernet';
    }
    if (values.contains(ConnectivityResult.wifi)) return 'Wi-Fi';
    if (values.contains(ConnectivityResult.mobile)) {
      return zh ? '移动网络' : 'Mobile';
    }
    if (values.contains(ConnectivityResult.bluetooth)) {
      return zh ? '蓝牙网络' : 'Bluetooth';
    }
    if (values.contains(ConnectivityResult.none)) {
      return zh ? '无网络' : 'Offline';
    }
    // A VPN transport alone does not tell us what carries the tunnel.
    return zh ? '接入未知' : 'Unknown';
  }

  // The session clock is sampled every five seconds. Do not imply a
  // second-by-second timer or count time independently of the native session.
  String _elapsed(int milliseconds, bool zh) {
    final time = Duration(milliseconds: milliseconds);
    if (time.inMinutes == 0) return zh ? '不足 1 分钟' : '<1 min';
    if (time.inHours == 0) {
      return zh ? '${time.inMinutes} 分钟' : '${time.inMinutes} min';
    }
    final minutes = time.inMinutes % 60;
    return zh ? '${time.inHours}时$minutes分' : '${time.inHours}h ${minutes}m';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final network = _network(ref.watch(connectivityResultsProvider), zh);
    final runtime = session == HeroSession.active
        ? ref.watch(runTimeProvider)
        : null;
    final elapsed = runtime != null && runtime >= 0
        ? _elapsed(runtime, zh)
        : null;
    final medallionSize = layout.geometry(26);
    final medallionGap = layout.geometry(9);
    final medallionLuminous =
        surfaceState == HeroLinkState.active ||
        surfaceState == HeroLinkState.paused ||
        surfaceState == HeroLinkState.failed;
    // Keep row height deterministic across states at every viewport/font scale:
    // standard 384 dp @ 1.0x uses a single horizontal instrument band inside
    // the capsule; compact or large-font viewports wrap details cleanly to a
    // second line inside the capsule without overflow.
    final stackDetails =
        layout.requiresReflow || layout.isCompact || layout.textScale > 1.15;

    return HeroStatusGlassCapsule(
      state: surfaceState,
      borderRadius: layout.geometry(14),
      padding: EdgeInsets.symmetric(
        horizontal: layout.geometry(12),
        vertical: layout.geometry(9),
      ),
      minHeight: layout.geometry(48),
      builder: (context, capsule) {
        final secondary = context.typography.dashboardSessionDetail.copyWith(
          color: capsule.secondaryInk,
        );
        final details = Wrap(
          spacing: layout.geometry(5),
          runSpacing: layout.geometry(2),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              network,
              semanticsLabel: zh ? '网络接入，$network' : 'Network, $network',
              style: secondary,
            ),
            if (elapsed != null) ...[
              ExcludeSemantics(child: Text('·', style: secondary)),
              Text(
                elapsed,
                semanticsLabel: zh
                    ? '会话时长，$elapsed'
                    : 'Session duration, $elapsed',
                style: secondary,
                textDirection: TextDirection.ltr,
              ),
            ],
          ],
        );

        final showLiveDot = capsule.liveDotColor.a > 0.01;
        final header = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HeroIdentityMark(
              state: session.mark,
              height: medallionSize,
              ink: capsule.medallionInk,
              luminous: medallionLuminous,
            ),
            SizedBox(width: medallionGap),
            Flexible(
              child: Text(
                session.status(context.appLocalizations, zh),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.selectedRowTitle.copyWith(
                  color: capsule.titleInk,
                ),
              ),
            ),
            if (showLiveDot) ...[
              SizedBox(width: layout.geometry(7)),
              ExcludeSemantics(
                child: Container(
                  width: layout.geometry(6),
                  height: layout.geometry(6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: capsule.liveDotColor,
                    boxShadow: [
                      BoxShadow(
                        color: capsule.liveDotGlow,
                        blurRadius: 5,
                        spreadRadius: 0.5,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );

        if (stackDetails) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              SizedBox(height: layout.geometry(6)),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: layout.textScale > 1.5
                      ? 0
                      : medallionSize + medallionGap,
                ),
                child: details,
              ),
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(child: header),
            SizedBox(width: layout.geometry(10)),
            details,
          ],
        );
      },
    );
  }
}

class _SessionAction extends StatelessWidget {
  const _SessionAction({
    required this.label,
    required this.session,
    required this.layout,
    required this.onTap,
  });

  final String label;
  final HeroSession session;
  final DashboardResponsiveLayout layout;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(surge.radii.button);

    final Color foregroundColor;
    final BoxDecoration pillDecoration;
    switch (session) {
      case HeroSession.idle || HeroSession.starting:
        foregroundColor = Colors.white;
        const emeraldTop = Color(0xFF1E7853);
        const emeraldBottom = Color(0xFF176344);
        final alpha = session.busy ? 0.84 : 1.0;
        pillDecoration = BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              emeraldTop.withValues(alpha: alpha),
              emeraldBottom.withValues(alpha: alpha),
            ],
          ),
          border: Border.all(
            width: 0.8,
            color: Colors.white.withValues(alpha: dark ? 0.18 : 0.28),
          ),
          boxShadow: [
            BoxShadow(
              color: emeraldBottom.withValues(alpha: dark ? 0.30 : 0.24),
              blurRadius: 8,
              spreadRadius: -1,
              offset: const Offset(0, 3),
            ),
          ],
        );
      case HeroSession.paused || HeroSession.pausing || HeroSession.resuming:
        foregroundColor = dark
            ? const Color(0xFFFBD28A)
            : const Color(0xFF734008);
        pillDecoration = BoxDecoration(
          color: dark ? const Color(0xFF3B2813) : const Color(0xFFFDF0D8),
          borderRadius: radius,
          border: Border.all(
            width: 0.8,
            color: dark
                ? const Color(0xFFF6B856).withValues(alpha: 0.35)
                : const Color(0xFFD08726).withValues(alpha: 0.38),
          ),
        );
      case HeroSession.failed:
        foregroundColor = dark
            ? const Color(0xFFFFB4AE)
            : const Color(0xFF8C1D18);
        pillDecoration = BoxDecoration(
          color: dark ? const Color(0xFF3E1D1D) : const Color(0xFFFDEAEA),
          borderRadius: radius,
          border: Border.all(
            width: 0.8,
            color: dark
                ? const Color(0xFFFF6B61).withValues(alpha: 0.34)
                : const Color(0xFFC9362B).withValues(alpha: 0.32),
          ),
        );
      case HeroSession.active || HeroSession.stopping:
        foregroundColor = dark
            ? const Color(0xFFF5F5F2)
            : const Color(0xFF2B2B28);
        pillDecoration = BoxDecoration(
          color: dark ? const Color(0xFF303133) : const Color(0xFFF1F0EB),
          borderRadius: radius,
          border: Border.all(
            width: 0.8,
            color: dark
                ? Colors.white.withValues(alpha: 0.14)
                : const Color(0xFFD1D0CA),
          ),
        );
    }

    return Semantics(
      button: true,
      enabled: !session.busy,
      child: SurgePressable(
        onTap: session.busy ? null : onTap,
        borderRadius: radius,
        overlayFeedback: false,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: layout.geometry(5)),
          child: Container(
            constraints: BoxConstraints(
              minWidth: layout.geometry(84),
              minHeight: layout.geometry(34),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: layout.geometry(12),
              vertical: layout.geometry(4),
            ),
            decoration: pillDecoration,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (session.busy) ...[
                  if (!reduceMotion) ...[
                    SizedBox.square(
                      dimension: layout.geometry(12),
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: foregroundColor,
                      ),
                    ),
                    SizedBox(width: layout.geometry(6)),
                  ],
                ] else ...[
                  if (session == HeroSession.idle ||
                      session == HeroSession.paused)
                    SlIcon(
                      SurgeIcons.play,
                      color: foregroundColor,
                      size: layout.geometry(15),
                    )
                  else if (session == HeroSession.failed)
                    SlIcon(
                      SurgeIcons.replay,
                      color: foregroundColor,
                      size: layout.geometry(14),
                    )
                  else
                    CustomPaint(
                      size: Size.square(layout.geometry(14)),
                      painter: _PowerGlyph(foregroundColor),
                    ),
                  SizedBox(width: layout.geometry(5)),
                ],
                Text(
                  label,
                  style: context.typography.dashboardSessionAction.copyWith(
                    color: foregroundColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PowerGlyph extends CustomPainter {
  const _PowerGlyph(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.width * .095;
    final center = Offset(size.width * .5, size.height * .55);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: size.width * .35),
      -0.89,
      4.92,
      false,
      pen,
    );
    canvas.drawLine(
      Offset(center.dx, size.height * .09),
      Offset(center.dx, size.height * .46),
      pen,
    );
  }

  @override
  bool shouldRepaint(_PowerGlyph oldDelegate) => color != oldDelegate.color;
}

class _LegacyModeCard extends StatelessWidget {
  const _LegacyModeCard({
    required this.title,
    required this.modeLabel,
    required this.active,
    required this.isSmartPaused,
    required this.dynamicColor,
    required this.connecting,
    required this.failed,
    required this.statusLabel,
    required this.fillProgress,
    required this.height,
    required this.layout,
  });

  final String title;
  final String modeLabel;
  final bool active;
  final bool isSmartPaused;
  final bool dynamicColor;
  final bool connecting;
  final bool failed;
  final String statusLabel;
  final double fillProgress;
  final double height;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final progress = fillProgress.clamp(0.0, 1.0);
    final split = layout.requiresReflow;
    final useDynamicSurface = heroUsesDynamicSurfaceTreatment(
      dynamicColor: dynamicColor,
      isSmartPaused: isSmartPaused,
    );
    final activeFill = isSmartPaused
        ? surge.semantic.paused
        : surge.semantic.dashboardDynamicActive;
    const foregroundColor = Colors.white;
    final secondaryAlpha = lerpDouble(
      0.82,
      useDynamicSurface ? 0.92 : 0.82,
      progress,
    );
    final secondaryColor = foregroundColor.withValues(alpha: secondaryAlpha);
    final onBlue = progress > 0.5;

    return HeroActiveFill(
      activeFill: activeFill,
      builder: (context, animatedActiveFill, child) {
        final fillColor = Color.lerp(
          surge.semantic.dashboardInactive,
          animatedActiveFill,
          progress,
        )!;
        return Container(
          width: double.infinity,
          constraints: BoxConstraints(minHeight: height),
          height: split ? null : height,
          padding: EdgeInsets.symmetric(
            horizontal: layout.geometry(18),
            vertical: layout.legacy(10),
          ),
          decoration: BoxDecoration(
            color: fillColor,
            gradient: !useDynamicSurface && progress > 0.001
                ? LinearGradient(
                    colors: [
                      fillColor,
                      Color.lerp(fillColor, Colors.black, 0.16)!,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
          ),
          child: child,
        );
      },
      child: Builder(
        builder: (context) {
          final routeIcon = Container(
            width: layout.geometry(38),
            height: layout.geometry(38),
            decoration: useR49
                ? null
                : BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(layout.geometry(16)),
                  ),
            child: SlIcon(
              SurgeIcons.outboundMode,
              color: Colors.white,
              size: layout.geometry(21),
            ),
          );
          final labels = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.cardTitle.copyWith(
                  color: foregroundColor,
                ),
              ),
              SizedBox(height: layout.geometry(4)),
              Text(
                modeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.supporting.copyWith(
                  color: secondaryColor,
                ),
              ),
            ],
          );
          final status = _StatusPill(
            active: active,
            isSmartPaused: isSmartPaused,
            connecting: connecting,
            failed: failed,
            label: statusLabel,
            dynamicColor: useDynamicSurface,
            onBlue: onBlue,
            layout: layout,
          );
          if (split) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    routeIcon,
                    SizedBox(width: layout.geometry(12)),
                    Expanded(child: labels),
                  ],
                ),
                SizedBox(height: layout.geometry(8)),
                Align(alignment: Alignment.centerRight, child: status),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              routeIcon,
              SizedBox(width: layout.geometry(12)),
              Expanded(child: labels),
              SizedBox(width: layout.geometry(10)),
              status,
            ],
          );
        },
      ),
    );
  }
}

class HeroActiveFill extends StatefulWidget {
  const HeroActiveFill({
    super.key,
    required this.activeFill,
    required this.builder,
    required this.child,
  });

  final Color activeFill;
  final Widget Function(BuildContext context, Color fill, Widget? child)
  builder;
  final Widget child;

  @override
  State<HeroActiveFill> createState() => HeroActiveFillState();
}

class HeroActiveFillState extends State<HeroActiveFill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;
  ColorTween? _tween;
  late Color _displayed;

  /// True only while a real activeFill color transition is ticking.
  @visibleForTesting
  bool get debugIsAnimating => _controller.isAnimating;

  @override
  void initState() {
    super.initState();
    _displayed = widget.activeFill;
    _controller = AnimationController(vsync: this, duration: _heroFillDuration);
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) {
      return;
    }
    _displayed = widget.activeFill;
    _tween = null;
    if (mounted) {
      setState(() {});
    }
  }

  Color _currentVisualColor() {
    final tween = _tween;
    if (tween == null || !_controller.isAnimating) {
      return _displayed;
    }
    return tween.evaluate(_curve) ?? _displayed;
  }

  @override
  void didUpdateWidget(covariant HeroActiveFill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!heroActiveFillShouldAnimate(
      previous: oldWidget.activeFill,
      next: widget.activeFill,
    )) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _displayed = widget.activeFill;
      _tween = null;
      return;
    }
    final from = _currentVisualColor();
    _displayed = from;
    _tween = ColorTween(begin: from, end: widget.activeFill);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tween = _tween;
    if (MediaQuery.disableAnimationsOf(context) ||
        tween == null ||
        !_controller.isAnimating) {
      return widget.builder(context, widget.activeFill, widget.child);
    }
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        return widget.builder(
          context,
          tween.evaluate(_curve) ?? widget.activeFill,
          child,
        );
      },
      child: widget.child,
    );
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    required this.isStart,
    required this.isSmartPaused,
    required this.isSmartResuming,
    required this.loading,
    required this.label,
    required this.sheenController,
    required this.onPressed,
    required this.layout,
  });

  final bool isStart;
  final bool isSmartPaused;
  final bool isSmartResuming;
  final bool loading;
  final String label;
  final AnimationController? sheenController;
  final VoidCallback? onPressed;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final Color baseColor;
    if (isSmartPaused ||
        isSmartResuming ||
        label == context.appLocalizations.pausing) {
      baseColor = surge.semantic.state.heroPause;
    } else if ((isStart && !loading) ||
        label == context.appLocalizations.stopping) {
      baseColor = surge.semantic.state.heroStop;
    } else {
      baseColor = surge.semantic.state.heroStart;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: heroContrast.action(baseColor),
        borderRadius: BorderRadius.circular(layout.geometry(18)),
        boxShadow: [
          BoxShadow(
            color: baseColor.withValues(alpha: 0.2),
            blurRadius: layout.geometry(14),
            offset: Offset(0, layout.geometry(6)),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(layout.geometry(18)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: layout.geometry(74),
              minHeight: layout.legacy(28),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: layout.geometry(
                  loading && sheenController == null ? 8 : 12,
                ),
                vertical: layout.legacy(4),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Shimmer layer — only visible when loading
                  if (loading && sheenController != null)
                    Positioned.fill(
                      child: _ActionButtonSheen(controller: sheenController!),
                    ),
                  // Text label
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: context.typography.controlLabel.copyWith(
                          color: surge.semantic.state.onHeroAction,
                        ),
                      ),
                      // Animated dots during loading
                      if (loading && sheenController != null) ...[
                        const SizedBox(width: 2),
                        _LoadingDots(controller: sheenController!),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sliding sheen gradient that sweeps across the button during loading.
class _ActionButtonSheen extends StatelessWidget {
  const _ActionButtonSheen({required this.controller});

  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(surge.radii.card),
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          return FractionalTranslation(
            translation: Offset(-1.4 + controller.value * 2.8, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 52,
                decoration: BoxDecoration(gradient: heroContrast.sheen),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Three subtle dots that pulse during loading.
class _LoadingDots extends StatelessWidget {
  const _LoadingDots({required this.controller});

  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final t = controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Dot(opacity: _dotOpacity(t, 0)),
            _Dot(opacity: _dotOpacity(t, 1)),
            _Dot(opacity: _dotOpacity(t, 2)),
          ],
        );
      },
    );
  }

  double _dotOpacity(double t, int index) {
    final phase = (t + index / 3) % 1;
    return phase < 0.5 ? phase * 2 : (1 - phase) * 2;
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.opacity});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3,
      height: 3,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: opacity.clamp(0.0, 1.0)),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _SubscriptionSelectorBar extends ConsumerWidget {
  const _SubscriptionSelectorBar({
    required this.profileLabel,
    required this.currentProfileId,
    required this.legacy,
    required this.layout,
    this.surfaceState,
  });

  final String profileLabel;
  final int? currentProfileId;
  final LegacyHeroPresentation? legacy;
  final DashboardResponsiveLayout layout;
  final HeroLinkState? surfaceState;

  Color _statusColor(SurgeTheme surge, Brightness brightness) {
    if (surfaceState case final activeSurface?) {
      return HeroLivingSurface.secondaryInk(activeSurface, brightness, surge);
    }
    final state = legacy;
    if (state == null) return surge.textSecondary;
    if (state.failed) return surge.red;
    if (state.paused) return surge.orange;
    if (state.core == CoreStatus.connecting ||
        state.connecting ||
        state.active) {
      return surge.semantic.connected;
    }
    return surge.textSecondary.withValues(alpha: 0.48);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final profiles = ref.watch(profilesProvider);
    final statusColor = _statusColor(surge, brightness);
    final titleColor = surfaceState != null
        ? HeroLivingSurface.primaryInk(surfaceState!, brightness, surge)
        : surge.textPrimary;

    final title = context.typography.screenTitle.copyWith(color: titleColor);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: legacy == null
              ? Tooltip(
                  message: profileLabel,
                  excludeFromSemantics: true,
                  child: CompactProxyName(
                    name: profileLabel,
                    style: title,
                    inline: true,
                    refined: true,
                    trailingControl: true,
                  ),
                )
              : Text(
                  profileLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: title,
                ),
        ),
        SizedBox(width: layout.geometry(surfaceState != null ? 6 : 4)),
        AnimatedContainer(
          duration: SurgeMotion.reveal,
          child: SlIcon(
            SurgeIcons.expand,
            size: surfaceState != null
                ? layout.geometry(14)
                : layout.legacy(18),
            color: statusColor,
          ),
        ),
      ],
    );

    return SurgePressable(
      onTap: () => _showSubscriptionSelectorSheet(
        context,
        ref,
        profiles,
        currentProfileId,
      ),
      behavior: HitTestBehavior.opaque,
      child: surfaceState != null
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: 1,
                child: content,
              ),
            )
          : content,
    );
  }

  void _showSubscriptionSelectorSheet(
    BuildContext context,
    WidgetRef ref,
    List<Profile> profiles,
    int? currentProfileId,
  ) {
    showSheet(
      context: context,
      props: const SheetProps(isScrollControlled: false, materialPreview: true),
      builder: (sheetContext) {
        return AdaptiveSheetScaffold(
          materialPreview: true,
          title: context.appLocalizations.selectProfile,
          appBarActions: const [],
          body: useR54 && profiles.isEmpty
              ? NullStatus(
                  label: sheetContext.appLocalizations.noProfiles,
                  emptyIcon: SurgeIcons.profiles,
                  compact: true,
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  itemCount: profiles.length,
                  itemBuilder: (context, index) {
                    final profile = profiles[index];
                    final isSelected = profile.id == currentProfileId;
                    return DashboardSelectionRow(
                      name: profile.realLabel,
                      type: profile.type == ProfileType.url
                          ? 'URL'
                          : context.appLocalizations.local,
                      selected: isSelected,
                      onTap: () {
                        ref
                            .read(proxiesActionProvider.notifier)
                            .beginRuntimeProfileTransition(profile.id);
                        ref.read(currentProfileIdProvider.notifier).value =
                            profile.id;
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
        );
      },
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.active,
    required this.isSmartPaused,
    required this.connecting,
    required this.failed,
    required this.label,
    required this.dynamicColor,
    required this.onBlue,
    required this.layout,
  });

  final bool active;
  final bool isSmartPaused;
  final bool connecting;
  final bool failed;
  final String label;
  final bool dynamicColor;
  final bool onBlue;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final pill = heroContrast.pill(onBlue: onBlue, dynamicColor: dynamicColor);
    const textColor = Colors.white;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: layout.geometry(12),
        vertical: layout.legacy(9),
      ),
      decoration: BoxDecoration(
        color: pill.background,
        borderRadius: BorderRadius.circular(layout.geometry(20)),
        border: Border.all(color: pill.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PillStatusLight(
            active: active,
            isSmartPaused: isSmartPaused,
            connecting: connecting,
            failed: failed,
            onBlue: onBlue,
            size: layout.geometry(8),
          ),
          SizedBox(width: layout.geometry(7)),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: context.typography.badgeLabel.copyWith(color: textColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _PillStatusLight extends StatefulWidget {
  const _PillStatusLight({
    required this.active,
    required this.isSmartPaused,
    required this.connecting,
    required this.failed,
    required this.onBlue,
    required this.size,
  });

  final bool active;
  final bool isSmartPaused;
  final bool connecting;
  final bool failed;
  final bool onBlue;
  final double size;

  @override
  State<_PillStatusLight> createState() => _PillStatusLightState();
}

class _PillStatusLightState extends State<_PillStatusLight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _statusLightPulseDuration,
      lowerBound: 0.35,
      upperBound: 1,
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _PillStatusLight oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncAnimation() {
    if (widget.connecting && !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else {
      _controller.stop();
      _controller.value = 1;
    }
  }

  Color _color(SurgeTheme surge) {
    if (widget.failed) return surge.semantic.statusLightError;
    if (widget.isSmartPaused) return surge.semantic.statusLightPaused;
    if (widget.connecting || widget.active) {
      return surge.semantic.statusLightActive;
    }
    return widget.onBlue
        ? Colors.white.withValues(alpha: 0.75)
        : Colors.white.withValues(alpha: 0.72);
  }

  @override
  Widget build(BuildContext context) {
    if (NavigationTrace.enabled) {
      NavigationTrace.dashboardPulseRepeating = _controller.isAnimating;
    }
    final surge = SurgeTheme.of(context);
    final color = _color(surge);

    return FadeTransition(
      opacity: _opacity,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : SurgeMotion.reveal,
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: color.withValues(
                alpha:
                    !widget.active &&
                        !widget.connecting &&
                        !widget.failed &&
                        !widget.isSmartPaused
                    ? 0
                    : 0.32,
              ),
              blurRadius: 8,
              spreadRadius: 1,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.value,
    required this.onChanged,
    required this.layout,
    required this.unified,
  });

  final bool unified;
  final Mode value;
  final ValueChanged<Mode> onChanged;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SurgeSlidingSegmentedControl<Mode>(
      dashboardStyle: unified || dashboardFinishEnabled,
      value: value,
      onChanged: onChanged,
      items: [
        SurgeSegmentedItem(
          value: Mode.rule,
          label: context.appLocalizations.rule,
        ),
        SurgeSegmentedItem(
          value: Mode.direct,
          label: context.appLocalizations.direct,
        ),
        SurgeSegmentedItem(
          value: Mode.global,
          label: context.appLocalizations.global,
        ),
      ],
      height: unified ? layout.modeHitHeight : layout.controlHeight,
      trackHeight: unified ? layout.modeTrackHeight : null,
      padding: EdgeInsets.all(layout.legacy(3)),
      backgroundColor: unified
          ? Color.lerp(surge.card, surge.fill, .77)!
          : surge.fill,
      selectedSurfaceColor: surge.elevatedCard,
      selectedColor: surge.textPrimary,
      unselectedColor: surge.textSecondary,
      outerRadius: layout.geometry(unified ? 14 : 26),
      selectedRadius: layout.geometry(unified ? 11 : 24),
      labelStyle: context.typography.modeTabLabel,
      selectedLabelStyle: context.typography.selectedModeTabLabel,
      indicatorDuration: SurgeMotion.container,
      textDuration: SurgeMotion.state,
    );
  }
}

class _HeroDockSection extends ConsumerWidget {
  const _HeroDockSection({
    required this.layout,
    required this.mode,
    required this.onChangeMode,
  });

  final DashboardResponsiveLayout layout;
  final Mode mode;
  final ValueChanged<Mode> onChangeMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(currentGroupsStateProvider).value;
    final currentGroupName = ref.watch(
      currentProfileProvider.select((state) => state?.currentGroupName ?? ''),
    );
    final selectedGroupName =
        currentGroupName.isNotEmpty &&
            groups.any((g) => g.name == currentGroupName)
        ? currentGroupName
        : (groups.isNotEmpty ? groups.first.name : '');

    final selectedProxyName = selectedGroupName.isNotEmpty
        ? ref.watch(selectedProxyNameProvider(selectedGroupName))
        : null;

    final groupName = selectedGroupName.isEmpty ? '–' : selectedGroupName;
    final nodeName = selectedProxyName == null || selectedProxyName.isEmpty
        ? '–'
        : selectedProxyName;

    return HeroControlDock(
      layout: layout,
      mode: mode,
      onChangeMode: onChangeMode,
      groupName: groupName,
      nodeName: nodeName,
      onGroupTap: () => _showHeroGroupSelectorSheet(
        context,
        ref,
        groups,
        selectedGroupName,
      ),
      onNodeTap: selectedGroupName.isNotEmpty
          ? () => _showHeroNodeSelectorSheet(
              context,
              ref,
              selectedGroupName,
              selectedProxyName ?? '',
            )
          : null,
    );
  }
}

class _HeroProxySelectorBar extends ConsumerWidget {
  const _HeroProxySelectorBar({required this.layout});

  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(currentGroupsStateProvider).value;
    final currentGroupName = ref.watch(
      currentProfileProvider.select((state) => state?.currentGroupName ?? ''),
    );
    final selectedGroupName =
        currentGroupName.isNotEmpty &&
            groups.any((g) => g.name == currentGroupName)
        ? currentGroupName
        : (groups.isNotEmpty ? groups.first.name : '');

    final selectedProxyName = selectedGroupName.isNotEmpty
        ? ref.watch(selectedProxyNameProvider(selectedGroupName))
        : null;

    final groupName = selectedGroupName.isEmpty ? '–' : selectedGroupName;
    final nodeName = selectedProxyName == null || selectedProxyName.isEmpty
        ? '–'
        : selectedProxyName;
    void openGroup() =>
        _showHeroGroupSelectorSheet(context, ref, groups, selectedGroupName);
    final openNode = selectedGroupName.isNotEmpty
        ? () => _showHeroNodeSelectorSheet(
            context,
            ref,
            selectedGroupName,
            selectedProxyName ?? '',
          )
        : null;
    return SurgeDualSelectBar(
      dashboardStyle: dashboardFinishEnabled,
      firstSemanticLabel: context.appLocalizations.proxyGroup,
      secondSemanticLabel: context.appLocalizations.nodes,
      firstLabel: groupName,
      secondLabel: nodeName,
      onFirstTap: openGroup,
      onSecondTap: openNode,
      height: layout.controlHeight,
      padding: EdgeInsets.symmetric(horizontal: layout.geometry(14)),
      radius: layout.geometry(22),
      itemRadius: layout.geometry(18),
      dividerHeight: layout.geometry(16),
      dividerMargin: layout.geometry(10),
      iconSize: layout.geometry(16),
      labelGap: layout.geometry(2),
      itemVerticalInset: layout.legacy(3),
      labelStyle: context.typography.selectorLabel,
    );
  }
}

void _showHeroGroupSelectorSheet(
  BuildContext context,
  WidgetRef ref,
  List<Group> groups,
  String selectedGroupName,
) {
  showSheet(
    context: context,
    props: const SheetProps(isScrollControlled: true, materialPreview: true),
    builder: (sheetContext) {
      return SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: AdaptiveSheetScaffold(
          materialPreview: true,
          title: sheetContext.appLocalizations.proxyGroup,
          appBarActions: const [],
          body: useR54 && groups.isEmpty
              ? NullStatus(
                  label: sheetContext.appLocalizations.noProxyGroups,
                  emptyIcon: SurgeIcons.proxyGroup,
                  compact: true,
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  itemCount: groups.length,
                  itemBuilder: (context, index) {
                    final group = groups[index];
                    final isSelected = group.name == selectedGroupName;
                    return DashboardSelectionRow(
                      name: group.name,
                      type: group.type.name,
                      selected: isSelected,
                      onTap: () {
                        proxy_common.updateCurrentGroupName(group.name);
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
        ),
      );
    },
  );
}

void _showHeroNodeSelectorSheet(
  BuildContext context,
  WidgetRef ref,
  String groupName,
  String currentProxyName,
) {
  final groups = ref.read(groupsProvider);
  if (groups.isEmpty) return;
  final matchingGroups = groups.where((g) => g.name == groupName);
  final group = matchingGroups.isNotEmpty ? matchingGroups.first : groups.first;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: previewSheetBarrier(context),
    sheetAnimationStyle: bottomSheetAnimationStyle(context),
    elevation: currentSheetFinish == SheetFinish.original ? null : 0,
    builder: (_) => SizedBox(
      height: MediaQuery.of(context).size.height * 0.65,
      child: SheetProvider(
        type: SheetType.bottomSheet,
        child: DashboardNodeSelectionSheet(
          group: group,
          currentProxyName: currentProxyName,
        ),
      ),
    ),
  );
}

class DashboardNodeSelectionSheet extends ConsumerStatefulWidget {
  const DashboardNodeSelectionSheet({
    super.key,
    this.renewed = useR54,
    required this.group,
    required this.currentProxyName,
  });

  final bool renewed;
  final Group group;
  final String currentProxyName;

  @override
  ConsumerState<DashboardNodeSelectionSheet> createState() =>
      _DashboardNodeSelectionSheetState();
}

class _DashboardNodeSelectionSheetState
    extends ConsumerState<DashboardNodeSelectionSheet> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  String _searchQuery = '';
  bool _isDelayTesting = false;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _delayTest() async {
    if (_isDelayTesting) return;
    setState(() => _isDelayTesting = true);
    await proxy_common.delayTest(widget.group.all, widget.group.testUrl);
    if (mounted) setState(() => _isDelayTesting = false);
  }

  void _scrollToSelected(List<Proxy> proxies) {
    if (!_scrollController.hasClients) return;
    final selectedIndex = proxies.indexWhere(
      (p) => p.name == widget.currentProxyName,
    );
    if (selectedIndex == -1) return;
    // Each node card: padding vertical 10*2 + text ~18 + bottom margin 6 = ~44
    // Use a safe offset that ensures the item is visible near the top
    final targetOffset = (selectedIndex * 44.0) - 80;
    _scrollController.animateTo(
      targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: SurgeMotion.scroll,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final filteredProxies = widget.group.all
        .where(
          (p) =>
              _searchQuery.isEmpty ||
              p.name.toLowerCase().contains(_searchQuery.toLowerCase()),
        )
        .toList();

    final canLocate =
        !widget.renewed ||
        filteredProxies.any((p) => p.name == widget.currentProxyName);
    return AdaptiveSheetScaffold(
      materialPreview: true,
      title: context.appLocalizations.nodes,
      body: widget.renewed && widget.group.all.isEmpty
          ? NullStatus(
              renewed: true,
              label: context.appLocalizations.proxyGroupEmpty,
              emptyIcon: SurgeIcons.proxyGroup,
              compact: true,
            )
          : Column(
              children: [
                // Search field with embedded action buttons
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Builder(
                    builder: (context) => TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _searchQuery = value),
                      style: context.typography.body,
                      decoration: sheetGlassInput(
                        context,
                        InputDecoration(
                          hintText: context.appLocalizations.search,
                          hintStyle: context.typography.body.copyWith(
                            color: surge.textSecondary,
                          ),
                          prefixIcon: SlIcon(
                            SurgeIcons.search,
                            color: surge.textSecondary,
                            size: 20,
                          ),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(4),
                                onPressed: canLocate
                                    ? () => _scrollToSelected(filteredProxies)
                                    : null,
                                iconSize: 20,
                                icon: SlIcon(
                                  SurgeIcons.selector,
                                  color: !canLocate
                                      ? surge.textSecondary.withValues(
                                          alpha: .4,
                                        )
                                      : surge.textSecondary,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.all(4),
                                onPressed: _isDelayTesting ? null : _delayTest,
                                iconSize: 20,
                                icon: _isDelayTesting
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: surge.textSecondary,
                                        ),
                                      )
                                    : SlIcon(
                                        SurgeIcons.networkPing,
                                        color: surge.textSecondary,
                                      ),
                              ),
                            ],
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: surge.fill,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              surge.radii.input,
                            ),
                            borderSide: BorderSide(color: surge.separator),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              surge.radii.input,
                            ),
                            borderSide: BorderSide(color: surge.separator),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              surge.radii.input,
                            ),
                            borderSide: BorderSide(
                              color: surge.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Node list
                Expanded(
                  child: filteredProxies.isEmpty
                      ? widget.renewed
                            ? NullStatus(
                                renewed: true,
                                label: context.appLocalizations
                                    .noFilteredResults(
                                      context.appLocalizations.search,
                                    ),
                                emptyIcon: SurgeIcons.search,
                                compact: true,
                              )
                            : Center(
                                child: Text(
                                  context.appLocalizations.noData,
                                  style: context.typography.supporting,
                                ),
                              )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          itemCount: filteredProxies.length,
                          itemBuilder: (context, index) {
                            final proxy = filteredProxies[index];
                            return _NodeCard(
                              proxy: proxy,
                              group: widget.group,
                              isSelected: proxy.name == widget.currentProxyName,
                              onTap: () {
                                if (proxy_common.applyProxyGroupMemberTap(
                                  group: widget.group,
                                  tappedName: proxy.name,
                                )) {
                                  Navigator.of(context).pop();
                                }
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

class _NodeCard extends ConsumerWidget {
  const _NodeCard({
    required this.proxy,
    required this.group,
    required this.isSelected,
    required this.onTap,
  });

  final Proxy proxy;
  final Group group;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final delay = ref.watch(
      delayProvider(proxyName: proxy.name, testUrl: group.testUrl),
    );
    return DashboardSelectionRow(
      name: proxy.name,
      selected: isSelected,
      delay: delay,
      onTap: onTap,
    );
  }
}

class DashboardSelectionRow extends StatelessWidget {
  const DashboardSelectionRow({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    this.type,
    this.delay,
    this.renewal = useR53,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;
  final String? type;
  final int? delay;
  final bool renewal;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final title = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.typography.sheetRowTitle.copyWith(
        color: surge.textPrimary,
      ),
    );
    final type = this.type;
    final delay = this.delay;
    final delayColor = delay == null || delay == 0
        ? surge.textSecondary
        : delay < 0
        ? surge.red
        : utils.getDelayColor(delay) ?? surge.textSecondary;
    final badge = delay == null
        ? null
        : nodeDelayBadgeColors(context, accent: delayColor, selected: selected);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SurgeSelectableRow(
        selected: selected,
        onTap: onTap,
        presentation: SurgeSelectionPresentation.menu,
        showBorder: true,
        radius: surge.radii.menuRow,
        selectedSurfaceColor: surge.selectedFill,
        unselectedSurfaceColor: surge.fill,
        selectedBorderColor: surge.primary.withValues(alpha: 0.48),
        unselectedBorderColor: surge.separator,
        selectedBorderWidth: 1,
        unselectedBorderWidth: surge.spacing.hairline,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              if (!renewal && selected)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: surge.semantic.connected,
                    shape: BoxShape.circle,
                  ),
                  margin: const EdgeInsets.only(right: 8),
                ),
              Expanded(
                child: renewal && selected
                    ? Row(
                        children: [
                          Flexible(child: title),
                          const SelectionCheck(),
                        ],
                      )
                    : title,
              ),
              if (type != null) ...[
                if (renewal) const SizedBox(width: 8),
                Text(
                  type,
                  style: context.typography.sheetLabel.copyWith(
                    color: sheetMenuTypeColor(context, selected: selected),
                  ),
                ),
              ],
              if (badge != null && delay != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: badge.background,
                    borderRadius: BorderRadius.circular(surge.radii.metric),
                  ),
                  child: Text(
                    delay == 0
                        ? '...'
                        : delay > 0
                        ? '${delay}ms'
                        : 'Timeout',
                    style: context.typography.sheetLabel.copyWith(
                      color: badge.foreground,
                    ),
                  ),
                ),
              ],
              if (!renewal && selected) ...[
                const SizedBox(width: 8),
                SlIcon(SurgeIcons.success, size: 18, color: surge.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
