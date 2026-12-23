part of 'media_check.dart';

extension _MediaControls on _MediaCheckControlCard {
  AppBar _appBar(BuildContext context, String title) {
    final back = CommonScaffoldBackActionProvider.of(context)?.backAction;
    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: false,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.typography.appBarTitle,
      ),
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SlAppBarIconButton(
          icon: SurgeIcons.back,
          tooltip: context.appLocalizations.exit,
          onPressed: back ?? () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }

  Widget _workers(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final label = context.appLocalizations.concurrency;
    const limit = _ProfileMediaCheckViewState._maxConcurrency;
    final ink = checking ? surge.textSecondary : surge.textPrimary;
    final numberStyle = type.controlLabel.copyWith(color: ink);
    return Row(
      children: [
        Text(label, style: type.itemLabel.copyWith(color: ink)),
        const SizedBox(width: 7),
        Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Text('$limit', style: numberStyle),
            ),
            Text('$concurrency', style: numberStyle),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              trackShape: const RoundedRectSliderTrackShape(),
              thumbShape: const _WorkerThumb(),
              thumbColor: surge.primary,
              activeTrackColor: surge.primary.withValues(alpha: .8),
              inactiveTrackColor: surge.textPrimary.withValues(alpha: .13),
              activeTickMarkColor: Theme.of(
                context,
              ).colorScheme.onPrimary.withValues(alpha: .78),
              inactiveTickMarkColor: surge.textSecondary.withValues(alpha: .58),
              tickMarkShape: const RoundSliderTickMarkShape(
                tickMarkRadius: 1.1,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              overlayColor: surge.primary.withValues(alpha: .08),
            ),
            child: SizedBox(
              height: 48,
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                min: 1,
                max: limit.toDouble(),
                divisions: limit - 1,
                value: concurrency.toDouble(),
                semanticFormatterCallback: (v) => '$label ${v.round()}',
                onChanged: onConcurrencyChanged == null
                    ? null
                    : (v) {
                        if (concurrency != v.round()) {
                          onConcurrencyChanged!(v.round());
                        }
                      },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _observation(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final hours = observeIntervalLabel.endsWith('h');
    final count = observeIntervalLabel.substring(
      0,
      observeIntervalLabel.length - 1,
    );
    final interval = zh
        ? '间隔 $count ${hours ? '小时' : '分钟'}'
        : 'Every $count ${hours ? 'hr' : 'min'}';
    final label = context.appLocalizations.healthMonitoring;
    final ink = checking ? surge.textSecondary : surge.textPrimary;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      children: [
        Text(label, style: type.itemLabel.copyWith(color: ink)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SurgePressable(
                key: const Key('media-observation-interval'),
                enabled: onObserveIntervalTap != null,
                onTap: onObserveIntervalTap,
                compact: true,
                scaleFeedback: false,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          interval,
                          style: type.previewLabel.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      SlIcon(
                        SurgeIcons.replay,
                        size: 16,
                        color: checking ? surge.textSecondary : surge.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Semantics(
              toggled: observing,
              child: SurgePressable(
                semanticLabel: label,
                enabled: !checking,
                scaleFeedback: false,
                overlayFeedback: false,
                onTap: checking ? null : () => onObservingChanged(!observing),
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: ExcludeSemantics(
                      child: IgnorePointer(
                        child: SurgeSwitch(
                          glass: true,
                          value: observing,
                          onChanged: checking ? null : onObservingChanged,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildR39(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final l10n = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final reading = loading || loadFailed;
    final count = reading ? '—' : '$targetCount';
    final cached = reading ? '—' : '$cachedCount';
    final enabled = !reading && targetCount > 0;
    final secondary = type.supporting.copyWith(color: surge.textSecondary);
    final nodeLabel = zh ? '$count 个节点' : '$count ${l10n.nodes}';
    return SurgeCard(
      shadow: true,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _profileMenu(context),
                    Text(
                      '$nodeLabel  ·  ${l10n.cache} $cached',
                      style: secondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                key: const Key('media-check-run-button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 38),
                  elevation: 1,
                  shadowColor: Colors.black.withValues(alpha: .42),
                  backgroundBuilder: (context, states, child) => DecoratedBox(
                    decoration: const ShapeDecoration(
                      shape: StadiumBorder(),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, .18, .7, 1],
                        colors: [
                          Color(0x23FFFFFF),
                          Color(0x09FFFFFF),
                          Color(0x00000000),
                          Color(0x13000000),
                        ],
                      ),
                    ),
                    child: child,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: checking ? surge.red : surge.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  textStyle: type.controlLabel,
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                icon: SlIcon(
                  checking ? SurgeIcons.stop : SurgeIcons.play,
                  size: 20,
                ),
                onPressed: checking
                    ? onCancel
                    : enabled
                    ? onStart
                    : null,
                label: Text(checking ? l10n.stop : l10n.start),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _modes(context),
          const SizedBox(height: 4),
          _workers(context),
          _observation(context),
          if (checking) ...[
            Text(
              '${l10n.running} $runningCount · ${(progress * 100).round()}%',
              style: secondary,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              key: const Key('media-check-progress'),
              value: progress,
              minHeight: 3,
              color: surge.primary,
              backgroundColor: surge.fill,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _profileMenu(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final selected = this.profile;
    return CommonPopupBox(
      belowTarget: true,
      popup: LayoutBuilder(
        builder: (_, bounds) => Material(
          color: surge.elevatedCard,
          borderRadius: BorderRadius.circular(surge.radii.card),
          elevation: 3,
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: bounds.maxHeight * .45,
              maxWidth: bounds.maxWidth - 48,
            ),
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 6),
              shrinkWrap: true,
              itemCount: profiles.length,
              itemBuilder: (context, index) {
                final item = profiles[index];
                return Semantics(
                  selected: item.id == selected.id,
                  child: SurgePressable(
                    scaleFeedback: false,
                    onTap: () {
                      Navigator.of(context).pop();
                      onProfileChanged?.call(item);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            item.realLabel,
                            style:
                                (item.id == selected.id
                                        ? type.selectedRowTitle
                                        : type.rowTitle)
                                    .copyWith(
                                      color: item.id == selected.id
                                          ? surge.primary
                                          : surge.textPrimary,
                                    ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      targetBuilder: (open) => Semantics(
        label: context.appLocalizations.selectProfile,
        child: SurgePressable(
          enabled: onProfileChanged != null,
          onTap: onProfileChanged == null ? null : open,
          scaleFeedback: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    selected.realLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.rootAppBarTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SlIcon(SurgeIcons.down, size: 18, color: surge.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modes(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    // Keep the supporting dash in the same line box as a measured value.
    final placeholder = type.supporting.apply(
      fontSizeFactor: type.metricLarge.fontSize! / type.supporting.fontSize!,
      heightFactor: type.metricLarge.height! / type.supporting.height!,
      color: surge.textSecondary.withValues(alpha: .60),
    );
    Widget item(_MediaCheckFilter mode) {
      final selected = mode == filter;
      final measured = summary.sampled.contains(mode);
      final value = measured ? summary.valueFor(mode) : '—';
      final ink = selected ? surge.textPrimary : surge.textSecondary;
      return Semantics(
        selected: selected,
        child: SurgePressable(
          key: ValueKey('media-mode-${mode.coreMode}'),
          enabled: onFilterChanged != null,
          onTap: onFilterChanged == null ? null : () => onFilterChanged!(mode),
          scaleFeedback: false,
          overlayFeedback: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 5, 2, 14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  mode.label(context),
                  textAlign: TextAlign.center,
                  style: (selected ? type.selectedRowTitle : type.rowTitle)
                      .copyWith(color: ink),
                ),
                const SizedBox(height: 6),
                Transform.scale(
                  scale: measured ? 1 : .74,
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    style: measured
                        ? type.metricLarge.copyWith(color: ink)
                        : placeholder,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  mode == _MediaCheckFilter.youTubeCN
                      ? Localizations.localeOf(context).languageCode == 'zh'
                            ? '确认送中'
                            : 'Confirmed CN'
                      : mode.subtitle(context),
                  textAlign: TextAlign.center,
                  style: type.detailLabel.copyWith(color: surge.textSecondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        Divider(
          height: 1,
          thickness: surge.spacing.hairline,
          color: surge.separator,
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedAlign(
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional(filter.index - 1.0, 1),
              child: FractionallySizedBox(
                widthFactor: 1 / 3,
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: filter.color(surge)),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  builder: (_, tone, _) => CustomPaint(
                    size: const Size(double.infinity, 50),
                    painter: _ModeAccent(
                      tone!,
                      Theme.of(context).brightness == Brightness.dark,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final mode in _MediaCheckFilter.values)
                Expanded(child: item(mode)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModeAccent extends CustomPainter {
  const _ModeAccent(this.color, this.dark);
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height);
    final radius = size.width / 2;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(radius, size.height);
    const bounds = Rect.fromLTRB(-1, -1, 1, 0);
    final glow = RadialGradient(
      colors: [
        color.withValues(alpha: dark ? .23 : .16),
        color.withValues(alpha: dark ? .09 : .055),
        color.withValues(alpha: 0),
      ],
      stops: const [0, .48, 1],
    );
    canvas.drawRect(
      bounds,
      Paint()..shader = glow.createShader(const Rect.fromLTRB(-1, -1, 1, 1)),
    );
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center.translate(0, -1.25),
          width: 30,
          height: 2.5,
        ),
        const Radius.circular(1.25),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ModeAccent oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dark != dark;
}

class _WorkerThumb extends SliderComponentShape {
  const _WorkerThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(20);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final color = Color.lerp(
      sliderTheme.disabledThumbColor,
      sliderTheme.thumbColor,
      enableAnimation.value,
    )!;
    final radius = 9.5 + activationAnimation.value;
    final disc = Rect.fromCircle(center: center, radius: radius);
    canvas.drawShadow(
      Path()..addOval(disc),
      const Color(0x77000000),
      1.5,
      false,
    );
    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.lerp(color, Colors.white, .22)!,
        color,
        Color.lerp(color, Colors.black, .09)!,
      ],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = gradient.createShader(disc),
    );
    canvas.drawCircle(
      center,
      radius - .5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: .35),
    );
  }
}
