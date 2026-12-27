part of 'network_overview_card.dart';

class _ExitTile extends ConsumerStatefulWidget {
  const _ExitTile({
    required this.layout,
    required this.preview,
    required this.sample,
  });

  final DashboardResponsiveLayout layout;
  final bool preview, sample;

  @override
  ConsumerState<_ExitTile> createState() => _ExitTileState();
}

class _ExitTileState extends ConsumerState<_ExitTile> {
  IpInfo? _previous;
  bool _routeChanged = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.sample) return;
    NetworkDiagnosticsRevision.addListener(_revision);
    ref.listenManual(currentProfileIdProvider, (_, _) => _invalidate());
    ref.listenManual(isStartProvider, (_, _) => _invalidate());
    ref.listenManual(isSmartStoppedProvider, (_, _) => _invalidate());
    ref.listenManual(connectivityResultsProvider, (old, next) {
      if (old != null && !setEquals(old.toSet(), next.toSet())) _invalidate();
    });
    ref.listenManual(modeAndPortProvider, (_, _) => _revision());
  }

  void _revision() {
    if (ref.read(isStartProvider) && !ref.read(isSmartStoppedProvider)) {
      _invalidate();
    }
  }

  void _invalidate() {
    if (!mounted || _routeChanged) return;
    setState(() {
      _previous = null;
      _routeChanged = true;
    });
  }

  @override
  void dispose() {
    NetworkDiagnosticsRevision.removeListener(_revision);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _ExitTile(:layout, :sample, :preview) = widget;
    final visible =
        !sample &&
        !preview &&
        ref.watch(appForegroundProvider) &&
        ref.watch(currentPageLabelProvider) == PageLabel.dashboard;
    if (_routeChanged && visible && !_scheduled && ref.watch(initProvider)) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduled = false;
        if (!mounted ||
            widget.preview ||
            !ref.read(appForegroundProvider) ||
            ref.read(currentPageLabelProvider) != PageLabel.dashboard) {
          return;
        }
        // Cancel the previous path's in-flight request before accepting data.
        ref.invalidate(networkDetectionProvider);
        setState(() => _routeChanged = false);
        ref.read(networkDetectionProvider.notifier).startCheck(force: true);
      });
    }
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final fullTitle = DashboardModule.exit.label(zh);
    final shortTitle = zh ? '出口' : 'Exit';

    final result = sample ? null : ref.watch(networkDetectionProvider);
    final current = _routeChanged ? null : result?.ipInfo;
    if (current != null) _previous = current;
    final loading = !_routeChanged && result?.isLoading == true;
    final hasChecked = !_routeChanged && result?.hasChecked == true;
    final info = current ?? (loading || hasChecked ? _previous : null);
    final historical = current == null && info != null;
    final historyLabel = zh ? '上次检测' : 'Last check';
    final hasIp = sample || info != null;
    final countryCode = sample ? 'SG' : info?.countryCode;
    final hasFlag = countryCode != null && countryCode.length == 2;
    final headerText = preview ? fullTitle : shortTitle;

    final organization = sample ? 'Oracle Corporation' : info?.organization;
    final asn = sample ? 'AS31898' : info?.asn;
    final family = hasIp
        ? ((info?.ip ?? '').contains(':') ? 'IPv6' : 'IPv4')
        : null;
    final timeZone = sample ? 'UTC+8' : info?.timeZoneLabel;
    final city = info == null || info.city == null
        ? null
        : exitRegionLabel(info.countryCode, info.city, zh);
    final regionText = countryCode != null
        ? exitCountryName(countryCode, zh: zh)
        : loading
        ? labels.loading
        : hasChecked
        ? labels.timeout
        : (zh ? '点按检测' : 'Tap to check');

    final ipText = sample
        ? '203.0.113.27'
        : info?.ip ??
              (loading
                  ? (zh ? '正在检测出口' : 'Checking exit')
                  : hasChecked
                  ? (zh ? '点按重试' : 'Tap to retry')
                  : labels.networkDetection);

    final leadingIcon = hasFlag
        ? SizedBox.square(
            key: const ValueKey('dashboard-exit-flag'),
            dimension: layout.geometry(26),
            child: FittedBox(
              child: _RouteFlagBadge(
                countryCode: countryCode,
                layout: layout,
                preview: true,
              ),
            ),
          )
        : SlIcon(
            SurgeIcons.network,
            size: 18,
            color: hasIp
                ? surge.semantic.palette.connected
                : surge.textSecondary,
          );

    final regionWidget = DashboardTileLabel(
      regionText,
      style: context.typography.featuredTitle.copyWith(
        color: hasIp ? surge.textPrimary : surge.textSecondary,
      ),
    );

    final shorten = family == 'IPv6' && ipText.length > 17;
    final address = Text(
      shorten
          ? '${ipText.substring(0, 9)}…${ipText.substring(ipText.length - 5)}'
          : ipText,
      semanticsLabel: hasIp ? ipText : null,
      textDirection: hasIp ? TextDirection.ltr : null,
      textAlign: TextAlign.start,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: hasIp
          ? context.typography.dashboardAddress.copyWith(
              color: surge.dashboardPrimary,
            )
          : context.typography.detailLabel.copyWith(color: surge.textSecondary),
    );

    final ipWidget = hasIp
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: address,
          )
        : address;
    final detail = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    final browsing = DashboardBentoTileScope.browsingOf(context);
    final ids = [?asn, ?family].join(' · ');
    final body = Padding(
      padding: DashboardTileGrid.padding(layout),
      child: DashboardTileGrid(
        rows: [
          // Share the count line's 24 sp × 1.25 rhythm with Connections.
          SizedBox(
            height: 30 * math.max(1.0, layout.textScale),
            child: Row(
              children: [
                leadingIcon,
                const SizedBox(width: 6),
                Expanded(
                  child:
                      browsing ||
                          (!preview &&
                              !DashboardBentoTileScope.present(context))
                      ? regionWidget
                      : DashboardTileLabel(
                          headerText,
                          style: context.typography.sectionTitle.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                ),
                if (visible && loading)
                  SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: surge.semantic.palette.check,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 24 * math.max(1.0, layout.textScale),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ipWidget,
            ),
          ),
          if (historical)
            Row(
              children: [
                Expanded(
                  child: DashboardTileLabel(historyLabel, style: detail),
                ),
                if (!loading) Text(zh ? '重试' : 'Retry', style: detail),
              ],
            ),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  exitNetworkName(organization),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: detail,
                ),
              ),
              if (family != null) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(family, style: detail),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    if (sample || preview) return body;
    void refresh() {
      if (mounted &&
          !widget.preview &&
          ref.read(appForegroundProvider) &&
          ref.read(currentPageLabelProvider) == PageLabel.dashboard) {
        ref.read(networkDetectionProvider.notifier).startCheck(force: true);
      }
    }

    if (info == null || historical || !browsing) {
      return Semantics(
        button: true,
        enabled: visible && !loading,
        label: labels.networkDetection,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: visible && !loading ? refresh : null,
          child: body,
        ),
      );
    }
    return dashboardDetailTarget(
      context,
      DashboardModule.exit,
      body,
      () => [
        (zh ? '地区' : 'Region', regionText),
        if (city != null && city != regionText) (zh ? '城市' : 'City', city),
        (zh ? '时区' : 'Time zone', timeZone ?? '—'),
        (zh ? '公网 IP' : 'Public IP', info.ip),
        (zh ? '网络机构' : 'Organization', info.organization ?? '—'),
        (zh ? '网络标识' : 'Network', ids),
      ],
      actions: (sheet) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: zh ? '复制 IP' : 'Copy IP',
            icon: SlIcon(SurgeIcons.copy, size: 18, color: surge.textSecondary),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: info.ip));
              if (sheet.mounted) Navigator.of(sheet).pop();
            },
          ),
          IconButton(
            tooltip: zh ? '重新检测' : 'Check again',
            icon: SlIcon(
              SurgeIcons.refresh,
              size: 20,
              color: surge.textSecondary,
            ),
            onPressed: () {
              Navigator.of(sheet).pop();
              refresh();
            },
          ),
        ],
      ),
    );
  }
}
