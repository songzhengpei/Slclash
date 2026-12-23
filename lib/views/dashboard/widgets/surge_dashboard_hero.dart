import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/ui_renewal.dart';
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
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

// Preserve the last confirmed status, including failed retries and stopping
// from smart pause. Pending commands affect only the action and its lock.
class _HeroSessionPanelState extends State<HeroSessionPanel> {
  HeroSession? _confirmed;

  @override
  void didUpdateWidget(HeroSessionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.session;
    if (!previous.busy) _confirmed = previous;
  }

  @override
  Widget build(BuildContext context) {
    final phase = widget.session;
    final display = !phase.busy
        ? phase
        : _confirmed ??
              switch (phase) {
                HeroSession.resuming => HeroSession.paused,
                HeroSession.stopping ||
                HeroSession.pausing => HeroSession.active,
                _ => HeroSession.idle,
              };
    return widget._panel(context, display);
  }
}

class HeroSessionPanel extends StatefulWidget {
  @override
  State<HeroSessionPanel> createState() => _HeroSessionPanelState();

  const HeroSessionPanel({
    super.key,
    required this.session,
    required this.layout,
    required this.profileLabel,
    required this.mode,
    required this.onChangeMode,
    required this.onAction,
    this.currentProfileId,
  });

  final HeroSession session;
  final DashboardResponsiveLayout layout;
  final String profileLabel;
  final int? currentProfileId;
  final Mode mode;
  final FutureOr<void> Function(Mode) onChangeMode;
  final VoidCallback onAction;

  Widget _panel(BuildContext context, HeroSession display) {
    final appLocalizations = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    final surfaceState = display.mark;
    final subscriptionSelector = _SubscriptionSelectorBar(
      profileLabel: profileLabel,
      currentProfileId: currentProfileId,
      layout: layout,
      surfaceState: surfaceState,
    );
    final actionButton = _SessionAction(
      label: session.button(appLocalizations, zh),
      display: display,
      session: session,
      onTap: onAction,
      layout: layout,
    );

    return HeroLivingSurface(
      disconnecting: session == HeroSession.stopping,
      state: surfaceState,
      borderRadius: layout.geometry(22),
      padding: EdgeInsets.fromLTRB(
        layout.cardHorizontalPadding,
        layout.heroCardPadding,
        layout.cardHorizontalPadding,
        layout.heroCardPaddingBottom,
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
          // All gaps are *visual* gaps: the dock rows carry a touch-target
          // inset around their plates, so the gap bordering them subtracts
          // it instead of inheriting a different effective spacing.
          SizedBox(height: layout.heroRowGap),
          _SessionRow(session: display, layout: layout),
          SizedBox(height: layout.heroRowGap - layout.controlInset),
          _HeroDockSection(
            layout: layout,
            mode: mode,
            onChangeMode: onChangeMode,
          ),
        ],
      ),
    );
  }
}

/// The status and action both follow the same confirmed session.
class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.layout});

  final HeroSession session;
  final DashboardResponsiveLayout layout;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return HeroStatusGlassCapsule(
      state: session.mark,
      borderRadius: layout.geometry(13),
      padding: EdgeInsets.zero,
      minHeight: layout.heroStatusHeight,
      builder: (context, capsule) {
        final status = Text(
          session.status(context.appLocalizations, zh),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.typography.rowTitle.copyWith(color: capsule.titleInk),
        );

        return SizedBox(
          height: layout.heroStatusHeight,
          child: HeroSignal(
            state: session.mark,
            ink: capsule.medallionInk,
            labelWidth: TextPainter.computeWidth(
              text: TextSpan(text: status.data, style: status.style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.localeOf(context),
              maxLines: 1,
            ),
            skyInk: capsule.secondaryInk,
            label: _swapSession(
              context,
              KeyedSubtree(
                key: ValueKey(session),
                child: zh
                    ? _centerHan(context, status, layout.heroStatusHeight)
                    : status,
              ),
              status: true,
            ),
          ),
        );
      },
    );
  }
}

// Pin the alphabetic baseline to the row centre plus the distance to the
// visual centre of a Han character. This avoids font-dependent line padding.
Widget _centerHan(
  BuildContext context,
  Text text,
  double height, {
  double baselineOffsetEm = .35,
}) {
  final em = MediaQuery.textScalerOf(context).scale(text.style!.fontSize!);
  return SizedBox(
    height: height,
    child: Baseline(
      baseline: height / 2 + em * baselineOffsetEm,
      baselineType: TextBaseline.alphabetic,
      child: text,
    ),
  );
}

// Keep the dots, sky and light painted. Only the two labels exchange places.
Widget _swapSession(BuildContext context, Widget child, {bool status = false}) {
  if (MediaQuery.disableAnimationsOf(context) ||
      !TickerMode.valuesOf(context).enabled) {
    return child;
  }
  return ClipRect(
    child: AnimatedSwitcher(
      duration: SurgeDurations.slide,
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      transitionBuilder: (label, animation) => AnimatedBuilder(
        animation: animation,
        child: label,
        builder: (_, content) {
          final leaving = animation.status == AnimationStatus.reverse;
          final shift = (1 - animation.value) * (status ? .12 : .22);
          return ExcludeSemantics(
            excluding: leaving,
            child: FractionalTranslation(
              translation: Offset(0, leaving ? -shift : shift),
              child: Opacity(
                opacity: const Interval(.44, 1).transform(animation.value),
                child: content,
              ),
            ),
          );
        },
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: status ? AlignmentDirectional.centerStart : Alignment.center,
        children: [...previous, ?current],
      ),
      child: child,
    ),
  );
}

class _ActionDots extends CustomPainter {
  _ActionDots(this.ink, this.phase) : super(repaint: phase);
  final Color ink;
  final Animation<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < 3; i++) {
      final intensity =
          .7 + .3 * math.cos(2 * math.pi * (phase.value - i * .17));
      paint.color = ink.withValues(alpha: intensity);
      canvas.drawCircle(
        Offset((i + .5) * size.width / 3, size.height / 2),
        size.width / 12,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ActionDots oldDelegate) =>
      ink != oldDelegate.ink || phase != oldDelegate.phase;
}

class _SessionAction extends StatelessWidget {
  const _SessionAction({
    required this.label,
    required this.display,
    required this.session,
    required this.layout,
    required this.onTap,
  });

  final String label;
  final HeroSession display;
  final HeroSession session;
  final DashboardResponsiveLayout layout;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final background = switch (display.mark) {
      HeroLinkState.idle => palette.start,
      HeroLinkState.active => palette.stop,
      HeroLinkState.paused => palette.resume,
      HeroLinkState.failed => palette.stop,
      HeroLinkState.changing => throw StateError(
        'Action requires a settled state',
      ),
    };
    final ink = display == HeroSession.paused
        ? palette.onResume
        : palette.onAction;
    final style = context.typography.controlLabel
        .merge(SlclashTypeScale.heroAction)
        .copyWith(color: ink);
    final textScaler = MediaQuery.textScalerOf(context);
    final labelWidth = TextPainter.computeWidth(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: textScaler,
      locale: Localizations.localeOf(context),
      maxLines: 1,
    );
    const dotsWidth = 20.0;
    const dotsGap = 5.0;
    final reflow = layout.requiresReflow || layout.textScale > 1.6;
    final width = math.min(
      layout.cardInnerWidth * (reflow ? 1 : .49),
      // Reuse the resting insets for the dots, keeping both ends padded.
      math.max(76.0, labelWidth.ceilToDouble() + dotsWidth + dotsGap + 12) +
          (session.busy ? 8 : 0),
    );
    final height = math.max(26.0, textScaler.scale(style.fontSize!) + 11);
    final radius = BorderRadius.circular(height / 2);
    final caption = Text(label, textAlign: TextAlign.center, style: style);
    final duration =
        MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.valuesOf(context).enabled
        ? Duration.zero
        : SurgeDurations.selection;
    final dots = session.busy
        ? Padding(
            padding: const EdgeInsetsDirectional.only(start: dotsGap),
            child: SizedBox(
              width: dotsWidth,
              height: 8,
              child: HeroSignalMotion(
                state: HeroLinkState.changing,
                builder: (phase) => _ActionDots(ink, phase),
              ),
            ),
          )
        : const SizedBox.shrink();
    return Semantics(
      button: true,
      liveRegion: session.busy,
      excludeSemantics: session.busy,
      label: session.busy ? session.status(context.appLocalizations, zh) : null,
      enabled: !session.busy,
      child: SurgePressable(
        enabled: !session.busy,
        onTap: session.busy ? null : onTap,
        borderRadius: radius,
        overlayFeedback: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: width,
              height: height,
              decoration: BoxDecoration(
                borderRadius: radius,
                color: background,
              ),
              child: _swapSession(
                context,
                FittedBox(
                  key: ValueKey(label),
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      zh
                          ? _centerHan(
                              context,
                              caption,
                              height,
                              baselineOffsetEm: .41,
                            )
                          : caption,
                      if (duration == Duration.zero)
                        dots
                      else
                        AnimatedSize(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          alignment: AlignmentDirectional.centerStart,
                          child: dots,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SubscriptionSelectorBar extends ConsumerWidget {
  const _SubscriptionSelectorBar({
    required this.profileLabel,
    required this.currentProfileId,
    required this.layout,
    required this.surfaceState,
  });

  final String profileLabel;
  final int? currentProfileId;
  final DashboardResponsiveLayout layout;
  final HeroLinkState surfaceState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surge = SurgeTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final profiles = ref.watch(profilesProvider);
    final statusColor = HeroLivingSurface.secondaryInk(
      surfaceState,
      brightness,
      surge,
    );
    final titleColor = HeroLivingSurface.primaryInk(
      surfaceState,
      brightness,
      surge,
    );

    final title = context.typography.screenTitle.copyWith(color: titleColor);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Tooltip(
            message: profileLabel,
            excludeFromSemantics: true,
            child: CompactProxyName(
              name: profileLabel,
              style: title,
              inline: true,
              refined: true,
              trailingControl: true,
            ),
          ),
        ),
        SizedBox(width: layout.geometry(6)),
        AnimatedContainer(
          duration: SurgeMotion.reveal,
          child: SlIcon(
            SurgeIcons.expand,
            size: layout.geometry(14),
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: content,
        ),
      ),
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

class _HeroDockSection extends ConsumerWidget {
  const _HeroDockSection({
    required this.layout,
    required this.mode,
    required this.onChangeMode,
  });

  final DashboardResponsiveLayout layout;
  final Mode mode;
  final FutureOr<void> Function(Mode) onChangeMode;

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
      onGroupTap: () =>
          _showHeroGroupSelectorSheet(context, ref, groups, selectedGroupName),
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
