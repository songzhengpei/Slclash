import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String connectionHost(String host, String port) =>
    port.isNotEmpty && host.contains(':') && !host.startsWith('[')
    ? '[$host]'
    : host;

class TrackerInfoItem extends ConsumerWidget {
  final TrackerInfo trackerInfo;
  final Function(String)? onClickKeyword;
  final Widget? trailing;
  final String detailTitle;
  final bool showDivider;

  const TrackerInfoItem({
    super.key,
    required this.trackerInfo,
    this.onClickKeyword,
    this.trailing,
    required this.detailTitle,
    this.showDivider = true,
  });

  static double get subTitleHeight {
    return globalState.measure.bodySmallHeight + 20;
  }

  static Future<ImageProvider?> _getPackageIcon(TrackerInfo connection) async {
    return await app?.getPackageIcon(connection.metadata.process);
  }

  String _getSourceText(BuildContext context, TrackerInfo trackerInfo) {
    final progress = trackerInfo.progressText.isNotEmpty
        ? '${trackerInfo.progressText} · '
        : '';
    final traffic = Traffic(up: trackerInfo.upload, down: trackerInfo.download);
    return '${trackerInfo.start.getLastUpdateTimeDesc(context)} · $progress${traffic.desc}';
  }

  @override
  Widget build(BuildContext context, ref) {
    final surge = SurgeTheme.of(context);
    final showProcessIcon = ref.watch(
      effectivePatchProvider.select(
        (state) =>
            state.findProcessMode == FindProcessMode.always && system.isAndroid,
      ),
    );
    final process = trackerInfo.metadata.process;

    return SurgePressable(
      scaleFeedback: false,
      overlayInsets: EdgeInsets.symmetric(vertical: surge.spacing.hairline),
      overlayBaseColor: surge.card,
      onTap: () {
        showExtend(
          context,
          builder: (_) {
            return AdaptiveSheetScaffold(
              body: TrackerInfoDetailView(trackerInfo: trackerInfo),
              title: detailTitle,
              appBarActions: const [],
            );
          },
        );
      },
      child: useR45
          ? ActivityTrackerRow(
              info: trackerInfo,
              processIcon: showProcessIcon && process.isNotEmpty
                  ? _TrackerProcessIcon(
                      trackerInfo: trackerInfo,
                      onTap: onClickKeyword == null
                          ? null
                          : () => onClickKeyword!(process),
                    )
                  : null,
              trailing: trailing,
              onKeyword: onClickKeyword,
              showDivider: showDivider,
            )
          : Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 58),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showProcessIcon && process.isNotEmpty)
                              _TrackerProcessIcon(
                                trackerInfo: trackerInfo,
                                onTap: onClickKeyword == null
                                    ? null
                                    : () => onClickKeyword!(process),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    trackerInfo.desc,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.typography.rowTitle.copyWith(
                                      color: surge.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    _getSourceText(context, trackerInfo),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.typography.techLabel
                                        .copyWith(color: surge.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            if (trailing != null) ...[
                              const SizedBox(width: 6),
                              trailing!,
                            ],
                          ],
                        ),
                        if (trackerInfo.chains.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 28,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.zero,
                              itemCount: trackerInfo.chains.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (_, index) {
                                final chain = trackerInfo.chains[index];
                                return _TrackerChainPill(
                                  label: chain,
                                  onTap: onClickKeyword == null
                                      ? null
                                      : () => onClickKeyword!(chain),
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (showDivider)
                  const Positioned(
                    left: 16,
                    right: 16,
                    bottom: 0,
                    child: SoftOsListDivider(),
                  ),
              ],
            ),
    );
  }
}

class SoftOsListSurface extends StatelessWidget {
  const SoftOsListSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SurgeListSurface(child: child);
  }
}

class SoftOsListDivider extends StatelessWidget {
  const SoftOsListDivider({super.key, this.alpha = 0.56});

  final double alpha;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Divider(
      height: 0,
      thickness: surge.spacing.hairline,
      color: surge.separator.withValues(alpha: alpha),
    );
  }
}

class _TrackerProcessIcon extends StatelessWidget {
  const _TrackerProcessIcon({required this.trackerInfo, this.onTap});

  final TrackerInfo trackerInfo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return FutureBuilder<ImageProvider?>(
      future: TrackerInfoItem._getPackageIcon(trackerInfo),
      builder: (_, snapshot) {
        if (!snapshot.hasData || snapshot.data == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(right: 10),
          child: SurgePressable(
            compact: true,
            borderRadius: BorderRadius.circular(surge.radii.compact),
            onTap: onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(surge.radii.compact),
              child: Image(
                image: snapshot.data!,
                gaplessPlayback: true,
                width: 34,
                height: 34,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TrackerChainPill extends StatelessWidget {
  const _TrackerChainPill({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(surge.radii.smallCard),
        child: Ink(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: surge.textSecondary.withValues(alpha: 0.055),
            borderRadius: BorderRadius.circular(surge.radii.smallCard),
            border: Border.all(
              color: surge.separator.withValues(alpha: 0.35),
              width: surge.spacing.hairline,
            ),
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.techLabel.copyWith(
                color: surge.textPrimary.withValues(alpha: 0.72),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TrackerInfoDetailView extends StatelessWidget {
  final TrackerInfo trackerInfo;

  const TrackerInfoDetailView({super.key, required this.trackerInfo});

  String _getRuleText() {
    final rule = trackerInfo.rule;
    final rulePayload = trackerInfo.rulePayload;
    if (rulePayload.isNotEmpty) {
      return '$rule($rulePayload)';
    }
    return rule;
  }

  String _getSourceText() {
    final sourceIP = trackerInfo.metadata.sourceIP;
    if (sourceIP.isEmpty) {
      return '';
    }
    final sourcePort = trackerInfo.metadata.sourcePort;
    if (sourcePort.isNotEmpty) {
      return '${connectionHost(sourceIP, sourcePort)}:$sourcePort';
    }
    return sourceIP;
  }

  String _getDestinationText() {
    final destinationIP = trackerInfo.metadata.destinationIP;
    if (destinationIP.isEmpty) {
      return '';
    }
    final destinationPort = trackerInfo.metadata.destinationPort;
    if (destinationPort.isNotEmpty) {
      return '${connectionHost(destinationIP, destinationPort)}:$destinationPort';
    }
    return destinationIP;
  }

  Widget _buildChains(BuildContext context) => ListItem(
    title: OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 20,
      overflowSpacing: 6,
      overflowAlignment: OverflowBarAlignment.end,
      children: [
        Text(
          Localizations.localeOf(context).languageCode == 'zh'
              ? '连接路径'
              : 'Connection path',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: [
            for (final chain in trackerInfo.chains)
              SelectableText(chain, style: context.typography.body),
          ],
        ),
      ],
    ),
  );

  Widget _buildItem({required String title, required String desc}) => ListItem(
    title: OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 16,
      overflowSpacing: 4,
      children: [
        Text(title),
        Text(desc, textAlign: TextAlign.end),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final meta = trackerInfo.metadata;
    final details = [
      _buildItem(
        title: appLocalizations.creationTime,
        desc: trackerInfo.start.showFull,
      ),
      if (meta.uid != 0) _buildItem(title: 'UID', desc: '${meta.uid}'),
      if (meta.network.isNotEmpty)
        _buildItem(title: appLocalizations.networkType, desc: meta.network),
      if (trackerInfo.rule.isNotEmpty)
        _buildItem(title: zh ? '规则原文' : 'Raw rule', desc: _getRuleText()),
      if (_getSourceText().isNotEmpty)
        _buildItem(title: appLocalizations.source, desc: _getSourceText()),
      if (_getDestinationText().isNotEmpty)
        _buildItem(
          title: appLocalizations.destination,
          desc: _getDestinationText(),
        ),
      _buildItem(
        title: appLocalizations.upload,
        desc: trackerInfo.upload.traffic.show,
      ),
      _buildItem(
        title: appLocalizations.download,
        desc: trackerInfo.download.traffic.show,
      ),
      if (trackerInfo.metadata.destinationGeoIP.isNotEmpty)
        _buildItem(
          title: appLocalizations.destinationGeoIP,
          desc: trackerInfo.metadata.destinationGeoIP.join(' '),
        ),
      if (trackerInfo.metadata.destinationIPASN.isNotEmpty)
        _buildItem(
          title: appLocalizations.destinationIPASN,
          desc: trackerInfo.metadata.destinationIPASN,
        ),
      if (trackerInfo.metadata.dnsMode != null)
        _buildItem(
          title: appLocalizations.dnsMode,
          desc: switch (meta.dnsMode!) {
            DnsMode.normal => zh ? '常规解析' : 'Normal',
            DnsMode.fakeIp => zh ? '虚拟地址 (fake-ip)' : 'Fake IP',
            DnsMode.redirHost =>
              zh ? '真实地址 (redir-host)' : 'Real IP (redir-host)',
            DnsMode.hosts => zh ? '本地主机映射' : 'Hosts',
          },
        ),
      if (trackerInfo.metadata.specialProxy.isNotEmpty)
        _buildItem(
          title: appLocalizations.specialProxy,
          desc: trackerInfo.metadata.specialProxy,
        ),
      if (trackerInfo.metadata.specialRules.isNotEmpty)
        _buildItem(
          title: appLocalizations.specialRules,
          desc: trackerInfo.metadata.specialRules,
        ),
      if (trackerInfo.metadata.remoteDestination.isNotEmpty)
        _buildItem(
          title: appLocalizations.remoteDestination,
          desc: trackerInfo.metadata.remoteDestination,
        ),
    ];
    return SelectionArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          if (meta.host.isNotEmpty || meta.destinationIP.isNotEmpty)
            _buildItem(
              title: zh ? '访问地址' : 'Address',
              desc: meta.host.isNotEmpty ? meta.host : _getDestinationText(),
            ),
          if (meta.process.trim().isNotEmpty)
            _buildItem(title: zh ? '发起应用' : 'App', desc: meta.process),
          if (trackerInfo.chains.isNotEmpty) _buildChains(context),
          if (trackerInfo.rule.isNotEmpty)
            _buildItem(
              title: zh ? '匹配规则' : 'Matched rule',
              desc: _ruleName(context, trackerInfo.rule),
            ),
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(
              zh ? '连接详情' : 'Connection details',
              style: context.typography.rowTitle,
            ),
            children: details,
          ),
        ],
      ),
    );
  }
}

// Preserve the core spelling in details and the source model, including unknown rules.
String _ruleName(BuildContext context, String raw) {
  if (Localizations.localeOf(context).languageCode != 'zh') return raw;
  return switch (raw.toLowerCase().replaceAll('-', '')) {
    'domain' => '完整域名',
    'domainsuffix' => '域名后缀',
    'domainkeyword' => '域名关键词',
    'domainregex' => '域名正则',
    'processname' => '应用名称',
    'processpath' => '应用路径',
    'ipcidr' || 'ipcidr6' => 'IP 地址段',
    'geoip' => 'IP 归属',
    'geosite' => '域名分类',
    'ruleset' => '规则集',
    'match' => '默认规则',
    _ => raw,
  };
}

class ActivityTrackerRow extends StatelessWidget {
  const ActivityTrackerRow({
    super.key,
    required this.info,
    this.processIcon,
    this.trailing,
    this.onKeyword,
    this.showDivider = true,
  });
  final TrackerInfo info;
  final Widget? processIcon;
  final Widget? trailing;
  final ValueChanged<String>? onKeyword;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final meta = info.metadata;
    final target = connectionHost(
      meta.host.isNotEmpty ? meta.host : meta.destinationIP,
      meta.destinationPort,
    );
    final title = context.typography.compactRowTitle.copyWith(
      color: surge.textPrimary,
    );
    final secondary = context.typography.techLabel.copyWith(
      color: surge.textSecondary,
    );
    final traffic = Traffic(up: info.upload, down: info.download);
    final metric = trailing == null ? info.start.showTime.trim() : traffic.desc;
    final network = meta.network.toUpperCase();
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14, 9, trailing == null ? 14 : 6, 5),
          child: Row(
            children: [
              ?processIcon,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  target,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: title,
                                ),
                              ),
                              if (meta.destinationPort.isNotEmpty)
                                Text(':${meta.destinationPort}', style: title),
                            ],
                          ),
                        ),
                        if (network.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            network,
                            style: context.typography.badgeLabel.copyWith(
                              color: surge.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final path = Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final chain in info.chains)
                              SurgePressable(
                                compact: true,
                                onTap: onKeyword == null
                                    ? null
                                    : () => onKeyword!(chain),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    chain,
                                    style: secondary.copyWith(
                                      color: surge.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            if (info.rule.isNotEmpty)
                              Text(
                                _ruleName(context, info.rule),
                                style: secondary,
                              ),
                            if (meta.process.trim().isNotEmpty)
                              Text(meta.process, style: secondary),
                          ],
                        );
                        final value = Text(
                          metric,
                          style: secondary,
                          textAlign: TextAlign.end,
                        );
                        if (constraints.maxWidth <
                            MediaQuery.textScalerOf(context).scale(200)) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [path, value],
                          );
                        }
                        return ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 32),
                          child: Row(
                            crossAxisAlignment: info.chains.isEmpty
                                ? CrossAxisAlignment.center
                                : CrossAxisAlignment.start,
                            children: [
                              Expanded(child: path),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: constraints.maxWidth * .48,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: value,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (trailing != null)
                Tooltip(
                  message: Localizations.localeOf(context).languageCode == 'zh'
                      ? '断开此连接'
                      : 'Disconnect this connection',
                  child: trailing!,
                ),
            ],
          ),
        ),
        if (showDivider)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: SoftOsListDivider(alpha: .42),
          ),
      ],
    );
  }
}
