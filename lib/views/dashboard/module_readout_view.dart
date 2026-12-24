part of 'dashboard_modules_rows.dart';

class _ModuleView {
  _ModuleView(this.context, this.module, this.layout);

  final BuildContext context;
  final DashboardModule module;
  final DashboardResponsiveLayout layout;
  late final browsing = DashboardBentoTileScope.browsingOf(context);
  late final zh = Localizations.localeOf(context).languageCode == 'zh';
  late final surge = SurgeTheme.of(context);
  late final palette = surge.semantic.palette;
  late final primary = surge.dashboardPrimary;
  late final secondary = surge.dashboardSecondary;
  late final detail = context.typography.detailLabel.copyWith(
    color: surge.readableInk(surge.textSecondary, surge.card),
    fontFeatures: SlclashTypeScale.tabularFigures,
  );
  late final rowLabel = context.typography.compactRowTitle.copyWith(
    color: surge.textPrimary,
  );
  late final summary = context.typography.dashboardModuleSummary.copyWith(
    color: surge.textPrimary,
    fontFeatures: SlclashTypeScale.tabularFigures,
  );
  late final large = context.typography.dashboardModuleLarge.copyWith(
    color: primary,
    fontFeatures: SlclashTypeScale.tabularFigures,
  );

  late final suppressTrailing = DashboardBentoTileScope.suppressTrailingOf(
    context,
  );

  Widget header({
    required IconData icon,
    String? label,
    String? trailing,
    Color? iconColor,
    double maxTrailingWidth = 88,
  }) {
    final visibleTrailing = suppressTrailing ? null : trailing;
    return Row(
      children: [
        if (!browsing) ...[
          SlIcon(
            icon,
            size: 15,
            color: iconColor ?? surge.textSecondary,
            duotone: true,
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: browsing && module == DashboardModule.subscription
              ? DashboardTileLabel(label ?? module.label(zh), style: rowLabel)
              : Text(
                  label ?? module.label(zh),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: browsing
                      ? rowLabel
                      : context.typography.sectionTitle.copyWith(
                          color: surge.textSecondary,
                        ),
                ),
        ),
        if (visibleTrailing != null) ...[
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: layout.geometry(maxTrailingWidth),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(visibleTrailing, maxLines: 1, style: detail),
            ),
          ),
        ],
      ],
    );
  }

  Widget bar(double fraction, Color color) => LinearProgressIndicator(
    value: fraction.clamp(0, 1),
    minHeight: 4,
    borderRadius: BorderRadius.circular(4),
    color: color,
    backgroundColor: surge.fill,
  );

  Widget subscription(Profile? profile, {bool sample = false}) {
    final data = profile?.subscriptionInfo;
    final used = (data?.upload ?? 0) + (data?.download ?? 0);
    final hasQuota = data != null && data.total > 0;
    final isLocal =
        profile != null && profile.url.isEmpty && !hasQuota && used == 0;
    final expiry = data?.expire ?? 0;
    final hasExpiry = expiry > 0 && expiry <= 8640000000000;

    final heading = isLocal
        ? (zh ? '配置' : 'Profile')
        : browsing
        ? (zh ? '订阅用量' : 'Plan usage')
        : module.label(zh);

    String? trailingText;
    if (profile != null) {
      if (hasExpiry) {
        trailingText = _date(
          DateTime.fromMillisecondsSinceEpoch(expiry * 1000).toLocal(),
        );
      } else if (profile.url.isEmpty) {
        trailingText = zh ? '本地' : 'Local';
      } else {
        trailingText = _updateInterval(profile);
      }
    }

    final hasUsage = used > 0 || hasQuota;
    final updated = profile?.lastUpdateDate;
    final remaining = hasQuota
        ? (data.total - used).clamp(0, data.total)
        : null;
    final fraction = hasQuota ? (used / data.total).clamp(0.0, 1.0) : null;
    final right = hasExpiry && hasQuota
        ? (zh
              ? '${trailingText!.substring(5)} 到期'
              : 'Exp. ${trailingText!.substring(5)}')
        : hasQuota
        ? (zh ? '共 ${_bytes(data.total)}' : '${_bytes(data.total)} total')
        : trailingText;
    final left = profile == null
        ? (zh ? '未选择配置' : 'No profile selected')
        : remaining != null
        ? (zh ? '剩余 ${_bytes(remaining)}' : '${_bytes(remaining)} left')
        : hasUsage
        ? (zh ? '已用流量' : 'Data used')
        : (zh ? '最近更新' : 'Last update');
    return DashboardTileGrid(
      rows: [
        header(icon: SurgeIcons.profiles, label: heading),
        if (hasUsage)
          fit(
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                overviewMetricText(
                  number: used.traffic.value,
                  unit: used.traffic.unit,
                  style: large,
                  unitStyle: detail,
                ),
                if (hasQuota) ...[
                  const SizedBox(width: 6),
                  Text(zh ? '已用' : 'used', style: detail),
                ],
              ],
            ),
          )
        else
          fit(
            Text(
              updated == null ? '—' : _date(updated.toLocal()),
              style: updated == null
                  ? large.copyWith(color: surge.textSecondary)
                  : summary,
            ),
          ),
        if (fraction != null)
          bar(fraction, fraction > .85 ? palette.latencySlow : primary),
        _footer(left, right),
      ],
    );
  }

  Widget _footer(String left, String? right) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(child: fit(Text(left, style: detail))),
      if (right != null) ...[
        const SizedBox(width: 5),
        Flexible(child: fit(Text(right, style: detail), end: true)),
      ],
    ],
  );

  Widget connections(
    DashboardInsights? data, {
    required bool active,
    required bool paused,
    bool pending = false,
    bool sample = false,
  }) {
    final hasData = active && data != null;
    final bytes = hasData ? data.memoryBytes : null;
    final tcp = hasData ? data.tcp : 0;
    final udp = hasData ? data.udp : 0;
    final total = hasData ? data.connections : 0;
    final unknown = total - tcp - udp;
    final hasRatio = hasData && (tcp + udp > 0) && unknown >= 0;
    final parts = [
      (tcp, primary),
      (udp, secondary),
      (unknown, surge.inactive),
    ].where((e) => e.$1 > 0).toList();

    final heading =
        sample || (!browsing && DashboardBentoTileScope.present(context))
        ? module.label(zh)
        : (zh ? '连接' : 'Connections');

    final String? trailingText = !active
        ? (paused ? (zh ? '暂停' : 'Paused') : (zh ? '待命' : 'Idle'))
        : data == null
        ? pending
              ? (zh ? '保存后读取' : 'After save')
              : (zh ? '暂无数据' : 'No data')
        : bytes == null
        ? null
        : _bytes(bytes);

    final countText = !active
        ? '0'
        : data == null
        ? '—'
        : '$total';

    final breakdownText = active && data == null
        ? 'TCP — · UDP —'
        : 'TCP $tcp · UDP $udp${unknown > 0 ? (zh ? ' · 其他 $unknown' : ' · Other $unknown') : ''}';

    final titleIcon = SlIcon(
      SurgeIcons.connections,
      size: 16,
      color: active ? primary : surge.textSecondary,
      duotone: true,
    );

    final countWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: AnimatedSwitcher(
        duration:
            browsing && hasData && !MediaQuery.disableAnimationsOf(context)
            ? const Duration(milliseconds: 160)
            : Duration.zero,
        layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: Tween<double>(begin: .72, end: 1).animate(animation),
          child: child,
        ),
        child: Text(
          countText,
          key: ValueKey(countText),
          style: large.copyWith(color: hasData ? primary : surge.textSecondary),
        ),
      ),
    );

    final ratioTrack = hasRatio
        ? Row(
            spacing: 2,
            children: [
              for (final part in parts)
                Expanded(
                  flex: part.$1,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: part.$2,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          )
        : Container(
            height: 4,
            decoration: BoxDecoration(
              color: surge.fill,
              borderRadius: BorderRadius.circular(2),
            ),
          );

    final breakdownWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(breakdownText, maxLines: 1, style: detail),
    );

    if (browsing) {
      final count = Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: countWidget),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              zh ? '连接' : 'connections',
              style: detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
      final memory = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          bytes == null
              ? trailingText ?? (zh ? '内核内存 —' : 'Core memory —')
              : (zh ? '内核内存  $trailingText' : 'Core memory  $trailingText'),
          style: detail,
        ),
      );
      final protocols = unknown > 0
          ? breakdownWidget
          : Row(
              children: [
                for (final (label, value, end) in [
                  ('TCP', tcp, false),
                  ('UDP', udp, true),
                ])
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: end
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: Text(
                        '$label ${active && data == null ? '—' : value}',
                        style: hasRatio
                            ? detail.copyWith(color: end ? secondary : primary)
                            : detail,
                      ),
                    ),
                  ),
              ],
            );
      return DashboardTileGrid(rows: [count, memory, ratioTrack, protocols]);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: DashboardTileGrid(
        rows: [
          Row(
            children: [
              titleIcon,
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  heading,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typography.sectionTitle.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ),
              if (trailingText != null && !suppressTrailing) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: layout.geometry(76)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(trailingText, maxLines: 1, style: detail),
                  ),
                ),
              ],
            ],
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: layout.geometry(2)),
            child: countWidget,
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [ratioTrack, breakdownWidget],
          ),
        ],
      ),
    );
  }

  Widget health(DashboardNodes? nodes, {String? emptyReason}) {
    final h = nodes?.health;
    final total = h == null ? 0 : h.passed + h.failed + h.untested + h.expired;
    final hasData = h != null && total > 0;
    final tested = hasData && (h.passed + h.failed + h.expired > 0);
    final parts = hasData
        ? [
            (h.passed, primary),
            (h.failed, palette.latencyFailed),
            if (h.expired > 0) (h.expired, secondary),
            (h.untested, surge.fill),
          ]
        : const <(int, Color)>[];

    final matrix = ExcludeSemantics(
      child: CustomPaint(
        size: _HealthDotMatrixPainter.matrixSize,
        painter: _HealthDotMatrixPainter(parts, emptyColor: surge.fill),
      ),
    );

    // The count above the matrix already gives the number passing. Reserve
    // the last line for exceptions, keeping untested and expired distinct.
    final notes = <String>[
      if (!hasData)
        emptyReason ??
            (h == null
                ? (zh ? '暂无健康记录' : 'No health data')
                : (zh ? '暂无节点' : 'No nodes'))
      else if (!tested)
        zh ? '全部未测' : 'All untested'
      else if (h.passed == total)
        zh ? '全部达标' : 'All passed'
      else ...[
        if (h.failed > 0) zh ? '异常 ${h.failed}' : 'Fail ${h.failed}',
        if (h.untested > 0) zh ? '未测 ${h.untested}' : 'Untested ${h.untested}',
        if (h.expired > 0) zh ? '过期 ${h.expired}' : 'Expired ${h.expired}',
      ],
    ];
    final footer = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 4,
      children: [
        for (final note in notes)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(note, style: detail, maxLines: 1),
            ),
          ),
      ],
    );
    final ratio = !hasData
        ? '—'
        : tested
        ? '${h.passed} / $total'
        : '$total';
    final count = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(tested ? '${h.passed}' : ratio, style: large),
          const SizedBox(width: 5),
          Text(
            tested
                ? (zh ? '/ $total 节点达标' : '/ $total passed')
                : (zh ? '节点' : 'nodes'),
            style: detail,
          ),
        ],
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: layout.geometry(102)),
      child: DashboardTileGrid(
        rows: [
          if (browsing && hasData)
            count
          else
            header(
              icon: SurgeIcons.monitorHealth,
              trailing: hasData ? ratio : null,
              maxTrailingWidth: 70,
            ),
          matrix,
          footer,
        ],
      ),
    );
  }

  Widget fit(Widget child, {bool end = false}) => FittedBox(
    alignment: end
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart,
    fit: BoxFit.scaleDown,
    child: child,
  );

  Widget today(int? usage, String session, bool onlyProxy) {
    final amount = usage?.traffic;
    final value = fit(
      amount == null
          ? Text('—', style: large.copyWith(color: surge.textSecondary))
          : overviewMetricText(
              number: amount.value,
              unit: amount.unit,
              style: large,
              unitStyle: detail,
            ),
    );
    return DashboardTileGrid(
      rows: [
        header(icon: SurgeIcons.timeline),
        value,
        _footer(
          onlyProxy
              ? (zh ? '仅代理' : 'Proxy only')
              : (zh ? '含直连' : 'All traffic'),
          session,
        ),
      ],
    );
  }

  Widget hits(DashboardRuleHits? data, {String? message}) {
    final policy = data?.policy ?? 0;
    final direct = data?.direct ?? 0;
    final reject = data?.reject ?? 0;
    final total = policy + direct + reject;
    final parts = [
      (zh ? '策略' : 'Policy', policy, primary),
      (zh ? '直连' : 'Direct', direct, secondary),
      (zh ? '拦截' : 'Reject', reject, palette.latencyFailed),
    ];
    String percent(int count) =>
        total == 0 ? '—' : '${(count * 100 / total).round()}%';
    Widget metric(
      String label,
      int count,
      Color color, {
      bool primary = false,
    }) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (primary) Text(percent(count), style: large),
        if (primary) const SizedBox(width: 6),
        Text(label, style: detail.copyWith(color: color)),
        if (!primary) ...[
          const SizedBox(width: 4),
          Text(percent(count), style: detail.copyWith(color: color)),
        ],
      ],
    );
    final status =
        message ??
        (data == null
            ? (zh ? '保存后读取' : 'After save')
            : data.other > 0
            ? (zh ? '仅其他命中' : 'Other hits only')
            : (zh ? '暂无命中' : 'No hits yet'));
    return DashboardTileGrid(
      rows: [
        header(icon: SurgeIcons.timeline),
        if (total == 0)
          fit(Text(status, style: rowLabel))
        else
          fit(metric(parts.first.$1, policy, parts.first.$3, primary: true)),
        if (total == 0)
          bar(0, palette.selector)
        else
          Row(
            spacing: 2,
            children: [
              for (final (_, count, color) in parts)
                if (count > 0)
                  Expanded(
                    flex: count,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
            ],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 5,
          children: [
            for (final (label, count, color) in parts.skip(1))
              Flexible(child: fit(metric(label, count, color))),
          ],
        ),
      ],
    );
  }

  Widget week(DashboardArchive? archive) {
    final values = archive?.usage ?? const <int?>[];
    final valid = values.whereType<int>().toList();
    final total = valid.fold(0, (a, b) => a + b);
    final peak = valid.fold<int>(1, math.max);
    final now = DateTime.now();
    final days = zh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final accent = primary;
    final weekStyle = rowLabel.copyWith(
      color: detail.color,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    Widget dayColumn(int offset, double height) {
      final day = DateTime(now.year, now.month, now.day - offset);
      final n = values.length > offset
          ? values[values.length - 1 - offset]
          : null;
      final name = offset == 0 ? (zh ? '今' : 'Today') : days[day.weekday - 1];
      final ink = offset == 0 ? accent : surge.textSecondary;
      return Expanded(
        child: Semantics(
          excludeSemantics: true,
          label:
              '${_date(day)} ${n == null ? (zh ? '无记录' : 'No sample') : _bytes(n)}',
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (n == null)
                Text('—', style: detail.copyWith(color: surge.inactive))
              else
                Container(
                  key: ValueKey('usage-column-$offset'),
                  width: layout.geometry(14),
                  height: n == 0 ? 3 : math.max(6, n / peak * height),
                  decoration: BoxDecoration(
                    color: offset == 0 ? accent : ink.withValues(alpha: .38),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(name, style: detail.copyWith(color: ink)),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.hasBoundedHeight
            ? math.max(8.0, constraints.maxHeight - 54 * layout.textScale)
            : layout.geometry(44);
        return Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 5,
              children: [
                Expanded(
                  child: fit(
                    Text(
                      browsing
                          ? (zh ? '近七天' : 'Last 7 days')
                          : module.label(zh),
                      style: weekStyle,
                    ),
                  ),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      valid.isEmpty ? '—' : _bytes(total),
                      key: const ValueKey('usage-week-total'),
                      style: large,
                    ),
                  ),
                ),
                Expanded(
                  child: fit(
                    Text(
                      valid.isEmpty
                          ? (zh ? '暂无采样记录' : 'No samples yet')
                          : (zh
                                ? '已记录 ${valid.length}/7 天'
                                : '${valid.length}/7 days sampled'),
                      style: weekStyle,
                    ),
                    end: true,
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [for (int i = 6; i >= 0; i--) dayColumn(i, height)],
            ),
          ],
        );
      },
    );
  }

  Widget example() {
    const insight = DashboardInsights(
      connections: 48,
      tcp: 36,
      udp: 12,
      memoryBytes: 247463936,
    );
    const nodes = DashboardNodes(
      health: (passed: 162, failed: 20, untested: 12, expired: 0),
    );
    const archive = DashboardArchive(
      onlyProxy: true,
      usage: [
        251658240,
        429916160,
        null,
        188743680,
        346030080,
        173015040,
        134217728,
      ],
    );
    return switch (module) {
      DashboardModule.runtime => connections(
        insight,
        active: true,
        paused: false,
        sample: true,
      ),
      DashboardModule.health => health(nodes),
      DashboardModule.usage => week(archive),
      DashboardModule.ruleHits => hits((
        policy: 52,
        direct: 32,
        reject: 16,
        other: 0,
      )),
      DashboardModule.today => today(archive.usage.last, '01:27:36', true),
      DashboardModule.subscription => subscription(
        Profile.normal(
          label: zh ? '星云订阅' : 'Nebula',
          url: 'https://example.invalid/',
        ).copyWith(
          subscriptionInfo: const SubscriptionInfo(
            total: 107374182400,
            download: 38869454029,
            expire: 1802736000,
          ),
        ),
        sample: true,
      ),
      _ => throw StateError('Network diagnostics require their own host'),
    };
  }
}
