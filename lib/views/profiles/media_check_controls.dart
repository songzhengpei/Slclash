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
    final numberStyle = type.controlLabel.copyWith(
      color: ink,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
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
              trackHeight: 3.5,
              trackShape: const RoundedRectSliderTrackShape(),
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 8,
                elevation: 0,
                pressedElevation: 0,
              ),
              thumbColor: surge.primary,
              activeTrackColor: surge.primary,
              inactiveTrackColor: surge.textPrimary.withValues(alpha: .13),
              activeTickMarkColor: surge.onPrimary,
              inactiveTickMarkColor: surge.primary,
              tickMarkShape: const RoundSliderTickMarkShape(
                tickMarkRadius: 1.65,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              overlayColor: surge.primary.withValues(alpha: .08),
            ),
            child: SizedBox(
              height: 44,
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                min: 1,
                max: limit.toDouble(),
                divisions: limit - 1,
                value: concurrency.toDouble(),
                semanticFormatterCallback: (v) => '$label ${v.round()}',
                onChanged: onConcurrencyChanged == null
                    ? null
                    : (v) => onConcurrencyChanged!(v.round()),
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
        ? '每 $count ${hours ? '小时' : '分钟'}'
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
                            color: ink,
                            fontFeatures: SlclashTypeScale.tabularFigures,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      SlIcon(
                        SurgeIcons.chevronRight,
                        size: 16,
                        color: surge.textSecondary,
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
    final secondary = type.supporting.copyWith(
      color: surge.textSecondary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    final nodeLabel = zh ? '$count 个节点' : '$count ${l10n.nodes}';
    return SurgeCard(
      shadow: true,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _profileMenu(context)),
              const SizedBox(width: 10),
              _runButton(context, enabled: enabled),
            ],
          ),
          Text('$nodeLabel  ·  ${l10n.cache} $cached', style: secondary),
          const SizedBox(height: 15),
          _modes(context),
          const SizedBox(height: 2),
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

  Widget _runButton(BuildContext context, {required bool enabled}) {
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final l10n = context.appLocalizations;
    final label = zh
        ? (checking ? '停止' : '开始')
        : (checking ? l10n.stop : l10n.start);
    final interactive = checking || enabled;
    final style = context.typography.controlLabel.copyWith(
      color: interactive ? palette.onAction : surge.textSecondary,
    );
    final em = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    final height = math.max(26.0, em + 11);
    final caption = Text(label, style: style, textAlign: TextAlign.center);
    return SurgePressable(
      key: const Key('media-check-run-button'),
      enabled: interactive,
      onTap: checking
          ? onCancel
          : enabled
          ? onStart
          : null,
      overlayFeedback: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            key: const Key('media-action-capsule'),
            constraints: BoxConstraints(minHeight: height, minWidth: 76),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: !interactive
                  ? surge.fill
                  : checking
                  ? palette.stop
                  : palette.start,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: zh
                  ? SizedBox(
                      height: height,
                      child: Baseline(
                        baseline: height / 2 + em * .41,
                        baselineType: TextBaseline.alphabetic,
                        child: caption,
                      ),
                    )
                  : caption,
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileMenu(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final title = context.appLocalizations.selectProfile;
    final selected = this.profile;
    final select = onProfileChanged;
    return SurgePressable(
      semanticLabel: title,
      enabled: select != null,
      onTap: select == null
          ? null
          : () => globalState.showCommonDialog<void>(
              context: context,
              child: ConfigOptionDialog<int>(
                title: title,
                selected: selected.id,
                options: [
                  for (final item in profiles) (item.realLabel, '', item.id),
                ],
                onSelect: (id) =>
                    select(profiles.firstWhere((p) => p.id == id)),
              ),
            ),
      scaleFeedback: false,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Flexible(
              child: Text(
                selected.realLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.typography.rootAppBarTitle.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            SlIcon(SurgeIcons.down, size: 18, color: surge.textSecondary),
          ],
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
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  mode.label(context),
                  textAlign: TextAlign.center,
                  style: (selected ? type.selectedRowTitle : type.rowTitle)
                      .copyWith(color: ink),
                ),
                const SizedBox(height: 4),
                Transform.scale(
                  scale: measured ? 1 : .74,
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    style: measured
                        ? type.metricLarge.copyWith(
                            color: ink,
                            fontFeatures: SlclashTypeScale.tabularFigures,
                          )
                        : placeholder,
                  ),
                ),
                const SizedBox(height: 4),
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
                    size: const Size(double.infinity, 44),
                    painter: _ModeAccent(
                      tone!,
                      surge.brightness == Brightness.dark,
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
        color.withValues(alpha: dark ? .18 : .14),
        color.withValues(alpha: dark ? .065 : .05),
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
