part of 'media_check.dart';

class _R39ResultHeading extends StatelessWidget {
  const _R39ResultHeading({
    required this.title,
    required this.filter,
    this.lastCachedAt,
    this.onClear,
  });

  final String title;
  final _MediaCheckFilter filter;
  final int? lastCachedAt;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final stamp = lastCachedAt;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final clearLabel = zh
        ? '清除${filter.label(context)}检测缓存'
        : 'Clear ${filter.label(context)} results';
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      switch (filter) {
                        _MediaCheckFilter.chatGPT =>
                          zh ? 'GPT 检测结果' : 'GPT results',
                        _MediaCheckFilter.youTubeCN =>
                          zh ? 'YouTube 检测结果' : 'YouTube results',
                        _MediaCheckFilter.green =>
                          zh ? '健康检测结果' : 'Health results',
                      },
                      style: context.typography.mediaCheckTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    if (stamp != null)
                      Text(
                        context.appLocalizations.lastCheckedAt(
                          TimeOfDay.fromDateTime(
                            DateTime.fromMillisecondsSinceEpoch(stamp),
                          ).format(context),
                        ),
                        style: context.typography.detailLabel.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (stamp != null || onClear != null)
                IconButton(
                  tooltip: clearLabel,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: onClear,
                  color: surge.textSecondary,
                  icon: const SlIcon(SurgeIcons.delete, size: 17),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _R39EmptyResultCard extends StatelessWidget {
  const _R39EmptyResultCard({
    required this.title,
    required this.message,
    required this.filter,
    required this.hasTargets,
    required this.checking,
    required this.checked,
    this.lastCachedAt,
    this.onClear,
  });

  final String title;
  final String message;
  final _MediaCheckFilter filter;
  final bool hasTargets;
  final bool checking;
  final bool checked;
  final int? lastCachedAt;
  final VoidCallback? onClear;

  (String, String) _copy(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    if (!hasTargets) {
      return (message, zh ? '请选择含有节点的订阅' : 'Choose a profile with nodes.');
    }
    if (checking) return (zh ? '正在等待检测结果' : 'Waiting for results', '');
    if (checked) return (message, '');
    final start = context.appLocalizations.start;
    return switch (filter) {
      _MediaCheckFilter.chatGPT => (
        zh ? '尚未检测 GPT' : 'GPT not checked yet',
        zh
            ? '点「$start」查看节点的出口地区'
            : 'Tap $start to check node exit regions.',
      ),
      _MediaCheckFilter.youTubeCN => (
        zh ? '尚未检测 YouTube' : 'YouTube not checked yet',
        zh
            ? '点「$start」查找送中候选节点'
            : 'Tap $start to check for routing through China.',
      ),
      _MediaCheckFilter.green => (
        zh ? '尚未采集健康样本' : 'No health samples yet',
        zh
            ? '点「$start」采样，稳定性需多次观察'
            : 'Tap $start to sample. Stability takes several checks.',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final (heading, hint) = _copy(context);
    return SliverMainAxisGroup(
      slivers: [
        if (lastCachedAt != null || onClear != null)
          _R39ResultHeading(
            title: title,
            filter: filter,
            lastCachedAt: lastCachedAt,
            onClear: onClear,
          ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 36),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (checking)
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: surge.textSecondary,
                    ),
                  )
                else
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 150,
                      height: 94,
                      child: _R39EmptySignal(filter: filter),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(
                  heading,
                  textAlign: TextAlign.center,
                  style: context.typography.mediaCheckTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
                if (hint.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: context.typography.supporting.copyWith(
                      color: surge.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _R39ResultList extends StatelessWidget {
  const _R39ResultList({
    required this.rows,
    required this.filter,
    required this.cached,
    required this.lastCachedAt,
    required this.onClear,
  });

  final List<_MediaCheckRow> rows;
  final _MediaCheckFilter filter;
  final bool cached;
  final int? lastCachedAt;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SliverMainAxisGroup(
      slivers: [
        _R39ResultHeading(
          title: filter.subtitle(context),
          filter: filter,
          lastCachedAt: lastCachedAt,
          onClear: cached ? onClear : null,
        ),
        SliverList.separated(
          itemCount: rows.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            thickness: surge.spacing.hairline,
            indent: 16,
            endIndent: 16,
            color: surge.separator.withValues(alpha: .45),
          ),
          itemBuilder: (_, index) =>
              _R39ResultRow(row: rows[index], filter: filter),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _R39ResultRow extends StatelessWidget {
  const _R39ResultRow({required this.row, required this.filter});

  final _MediaCheckRow row;
  final _MediaCheckFilter filter;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final strings = context.appLocalizations;
    final result = row.result;
    final proxy = row.target.proxy;
    final locale = Localizations.localeOf(context);
    final zh = locale.languageCode == 'zh';
    final health = row.health;
    final isHealth = filter == _MediaCheckFilter.green;
    final isYoutube = filter == _MediaCheckFilter.youTubeCN;
    final item = isYoutube ? result?.youTube : result?.chatGPT;
    final https = result?.https;
    final code = isHealth
        ? ''
        : isYoutube
        ? item?.observedYouTubeRegion ?? ''
        : item?.region.trim().toUpperCase() ?? '';
    final premium = isYoutube ? item?.youTubePremiumEvidence : null;
    final region = mediaRegionName(code, locale);
    final history = isHealth && health.sampleCount > 0;
    final center = history
        ? '${(health.greenRate * 100).round()}%'
        : region.isEmpty
        ? '—'
        : region;
    final caption = history
        ? (zh ? '历史达标率' : 'Pass rate')
        : code == region
        ? ''
        : code;
    final detail = history
        ? [
            zh ? '${health.sampleCount} 次' : '${health.sampleCount} samples',
            if (health.greenStreak > 0)
              zh ? '连绿 ${health.greenStreak}' : 'Streak ${health.greenStreak}',
          ].join(' · ')
        : proxy.type;
    final delay = isHealth && https != null && https.delay > 0;
    final status = isHealth
        ? delay
              ? '${https.delay} ms'
              : https?.compactLabel ?? ''
        : switch (item?.status) {
            'clean' when !isYoutube && code.isNotEmpty =>
              zh ? '已识别' : 'Detected',
            'available' when premium == YouTubePremiumEvidence.pageMarker =>
              zh ? '页面标记' : 'Page marker',
            'available' when isYoutube && code.isNotEmpty && code != 'CN' =>
              zh ? '已识别' : 'Detected',
            'blocked' || 'disallowed_isp' || 'unsupported' => strings.blocked,
            'cn_confirmed' when item?.isYouTubeCNConfirmed == true =>
              strings.routedToChina,
            'cn_confirmed' || 'cn_inferred'
                when item?.isYouTubeCNInferred == true =>
              strings.possiblyRoutedToChina,
            'unavailable' => strings.unavailable,
            'timeout' => strings.timedOut,
            'failed' => zh ? '检测失败' : 'Failed',
            'skipped' || null => '',
            _ => strings.unknown,
          };
    final accent = switch (filter) {
      _MediaCheckFilter.chatGPT => item?.statusColor(surge),
      _MediaCheckFilter.youTubeCN => item?.youtubeColor(surge),
      _MediaCheckFilter.green => https?.statusColor(surge),
    };
    final evidence = isYoutube ? item?.evidence ?? '' : '';
    final hint = [
      if (row.running && status.isNotEmpty) status,
      if (row.expired) strings.expired,
      if (isHealth && https != null) 'HTTPS',
      if (premium == YouTubePremiumEvidence.pageMarker ||
          premium == YouTubePremiumEvidence.unavailableMarker)
        'Premium',
    ].join(' · ');
    final extra = [
      if (evidence.length > 12) evidence,
      if (history &&
          health.sampleCount > 1 &&
          health.medianDelay > 0 &&
          health.medianDelay != https?.delay)
        '${zh ? '中位延迟' : 'Median'} ${health.medianDelay} ms',
    ].join(' · ');
    final typography = context.typography;
    final secondary = typography.proxyCardSubtitle.copyWith(
      color: surge.textSecondary,
    );
    final emphasis = typography.controlLabel.copyWith(
      color: row.expired || row.running
          ? surge.textSecondary
          : surge.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final name = LongPressFullText(
      message: proxy.name,
      child: CompactProxyName(
        name: proxy.name,
        style: typography.compactRowTitle.copyWith(color: surge.textPrimary),
        refined: true,
      ),
    );
    final valueStyle = emphasis.copyWith(
      color: row.expired || row.running || accent == null
          ? surge.textSecondary
          : _readable(accent, surge),
    );
    final readout = delay && !row.running
        ? Text.rich(
            TextSpan(
              text: '${https.delay}',
              children: [
                TextSpan(
                  text: ' ms',
                  style: typography.mediaResultTitle.copyWith(
                    color: valueStyle.color,
                  ),
                ),
              ],
            ),
            style: valueStyle,
            textAlign: TextAlign.end,
          )
        : Text(
            row.running ? strings.checking : status,
            style: valueStyle,
            textAlign: TextAlign.end,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wideText =
              constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(12) * 24;
          final centerLabel = Text(
            center,
            style: emphasis,
            textAlign: wideText ? TextAlign.start : TextAlign.center,
          );
          Widget line(Widget left, Widget middle, Widget right) => Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (!wideText)
                Expanded(
                  flex: 53,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: left,
                  ),
                ),
              Expanded(flex: 21, child: middle),
              Expanded(flex: 26, child: right),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (wideText) ...[
                name,
                Text(detail, style: secondary),
                const SizedBox(height: 6),
              ],
              line(
                name,
                evidence.isNotEmpty && evidence.length <= 12
                    ? LongPressFullText(message: evidence, child: centerLabel)
                    : centerLabel,
                readout,
              ),
              if (!wideText || caption.isNotEmpty || hint.isNotEmpty) ...[
                const SizedBox(height: 3),
                line(
                  Text(detail, style: secondary),
                  Text(
                    caption,
                    style: secondary,
                    textAlign: wideText ? TextAlign.start : TextAlign.center,
                  ),
                  Text(hint, style: secondary, textAlign: TextAlign.end),
                ),
              ],
              if (extra.isNotEmpty) Text(extra, style: secondary),
            ],
          );
        },
      ),
    );
  }

  Color _readable(Color accent, SurgeTheme surge) {
    final base = surge.background.computeLuminance() + .05;
    for (var i = 0; i < 10; i++) {
      final ink = Color.lerp(accent, surge.textPrimary, i / 10)!;
      final value =
          Color.alphaBlend(ink, surge.background).computeLuminance() + .05;
      if (value / base >= 4.5 || base / value >= 4.5) return ink;
    }
    return surge.textPrimary;
  }
}
