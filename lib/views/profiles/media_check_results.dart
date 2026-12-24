part of 'media_check.dart';

class _MediaResultHeading extends StatelessWidget {
  const _MediaResultHeading({
    required this.filter,
    this.lastCachedAt,
    this.onClear,
  });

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
        padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 6, 2),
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
                          fontFeatures: SlclashTypeScale.tabularFigures,
                        ),
                      ),
                  ],
                ),
              ),
              if (stamp != null || onClear != null)
                Tooltip(
                  message: clearLabel,
                  excludeFromSemantics: true,
                  child: SurgePressable(
                    semanticLabel: clearLabel,
                    enabled: onClear != null,
                    onTap: onClear,
                    compact: true,
                    borderRadius: BorderRadius.circular(22),
                    child: SizedBox.square(
                      dimension: 44,
                      child: Center(
                        child: SlIcon(
                          SurgeIcons.delete,
                          size: 18,
                          color: onClear == null
                              ? surge.inactive
                              : surge.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaEmptyResultCard extends StatelessWidget {
  const _MediaEmptyResultCard({
    required this.message,
    required this.filter,
    required this.hasTargets,
    required this.checking,
    required this.checked,
    this.lastCachedAt,
    this.onClear,
  }) : onRetry = null;

  const _MediaEmptyResultCard.failure({
    required this.filter,
    required VoidCallback this.onRetry,
  }) : message = '',
       hasTargets = false,
       checking = false,
       checked = false,
       lastCachedAt = null,
       onClear = null;

  final String message;
  final _MediaCheckFilter filter;
  final bool hasTargets;
  final bool checking;
  final bool checked;
  final int? lastCachedAt;
  final VoidCallback? onClear;
  final VoidCallback? onRetry;

  (String, String) _copy(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    if (onRetry != null) {
      return (zh ? '节点读取失败' : 'Could not read nodes', '');
    }
    if (!hasTargets) {
      return (message, zh ? '请选择含有节点的订阅' : 'Choose a profile with nodes.');
    }
    if (checking) return (zh ? '正在等待检测结果' : 'Waiting for results', '');
    if (checked) return (message, '');
    final start = zh ? '开始' : context.appLocalizations.start;
    return switch (filter) {
      _MediaCheckFilter.chatGPT => (
        zh ? '尚未检测 GPT' : 'GPT not checked yet',
        zh ? '点「$start」查看节点的出口地区' : 'Tap $start to check node exit regions.',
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
    final (heading, hint) = _copy(context);
    final surge = SurgeTheme.of(context);
    return SliverMainAxisGroup(
      slivers: [
        _MediaResultHeading(
          filter: filter,
          lastCachedAt: lastCachedAt,
          onClear: onClear,
        ),
        SliverToBoxAdapter(
          child: SurgeCard(
            shadow: false,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (checking)
                  SizedBox(
                    height: 94,
                    child: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: surge.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 150,
                      height: 94,
                      child: _MediaEmptySignal(filter: filter),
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
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    child: Text(context.appLocalizations.reload),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MediaResultList extends StatelessWidget {
  const _MediaResultList({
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
    return SliverMainAxisGroup(
      slivers: [
        _MediaResultHeading(
          filter: filter,
          lastCachedAt: lastCachedAt,
          onClear: cached ? onClear : null,
        ),
        SliverPadding(
          // CommonScaffold already consumes the bottom system inset.
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, index) {
              final last = index == rows.length - 1;
              return SurgeSelectableRow(
                selected: false,
                showBorder: true,
                showDivider: !last,
                position: switch ((index == 0, last)) {
                  (true, true) => SurgeSelectableRowPosition.single,
                  (true, false) => SurgeSelectableRowPosition.first,
                  (false, true) => SurgeSelectableRowPosition.last,
                  (false, false) => SurgeSelectableRowPosition.middle,
                },
                child: _MediaResultRow(row: rows[index], filter: filter),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MediaResultRow extends StatelessWidget {
  const _MediaResultRow({required this.row, required this.filter});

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
    String statusHint() {
      if (row.expired) return strings.expired;
      if (row.running) return status;
      if (isHealth && https != null) return 'HTTPS';
      if (premium == YouTubePremiumEvidence.pageMarker ||
          premium == YouTubePremiumEvidence.unavailableMarker) {
        return 'Premium';
      }
      return '';
    }

    final hint = statusHint();
    final showMedian =
        history &&
        health.sampleCount > 1 &&
        health.medianDelay > 0 &&
        health.medianDelay != https?.delay;
    final typography = context.typography;
    final muted = surge.readableInk(surge.textSecondary, surge.card);
    final secondary = typography.proxyCardSubtitle.copyWith(
      color: muted,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    final emphasis = typography.controlLabel.copyWith(
      color: row.expired || row.running ? muted : surge.textPrimary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    final name = LongPressFullText(
      message: proxy.name,
      child: CompactProxyName(
        name: proxy.name,
        style: typography.compactRowTitle.copyWith(
          color: surge.textPrimary,
          fontFeatures: SlclashTypeScale.tabularFigures,
        ),
      ),
    );
    final valueStyle = emphasis.copyWith(
      color: row.expired || row.running || accent == null
          ? muted
          : surge.readableInk(accent, surge.card),
    );
    final readout = delay && !row.running
        ? Text.rich(
            TextSpan(
              text: '${https.delay}',
              children: [
                TextSpan(
                  text: ' ms',
                  style: secondary.merge(SlclashTypeScale.overviewLatencyUnit),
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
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
                  flex: 50,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: left,
                  ),
                ),
              Expanded(flex: 24, child: middle),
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
              if (evidence.length > 12) Text(evidence, style: secondary),
              if (showMedian)
                Text(
                  '${zh ? '中位延迟' : 'Median'} ${health.medianDelay} ms',
                  style: secondary,
                ),
            ],
          );
        },
      ),
    );
  }
}
