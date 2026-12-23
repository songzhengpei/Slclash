part of 'surge_dashboard_hero.dart';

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
