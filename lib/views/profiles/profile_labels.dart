part of 'profiles.dart';

class _ProfileTextBlock extends StatelessWidget {
  const _ProfileTextBlock({
    required this.profile,
    this.info = const [],
    this.showTypePill = false,
    this.selected = false,
  });

  final Profile profile;
  final List<Widget> info;
  final bool showTypePill;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      profile.realLabel,
                      style:
                          (selected
                                  ? context.typography.selectedRowTitle
                                  : context.typography.rowTitle)
                              .copyWith(color: surge.textPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (showTypePill) ...[
                    const SizedBox(width: 7),
                    // The small capitals end about 1 dp above the larger
                    // title's ink on Android, even on a shared baseline.
                    Transform.translate(
                      offset: const Offset(0, 1),
                      child: _ProfileTypeLabel(type: profile.type),
                    ),
                  ],
                ],
              ),
            ),
            if (selected) SelectionCheck(color: surge.semantic.palette.check),
          ],
        ),
        if (info.isNotEmpty)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: info,
          ),
      ],
    );
  }
}

class _ProfileTypeLabel extends StatelessWidget {
  const _ProfileTypeLabel({required this.type});

  final ProfileType type;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Text(
      type == ProfileType.file ? 'File' : type.name.toUpperCase(),
      maxLines: 1,
      textScaler: TextScaler.noScaling,
      style: SlclashTypeScale.profileTypeLabel.copyWith(
        color: surge.textSecondary,
      ),
    );
  }
}

class _ProfileListSummary extends StatelessWidget {
  const _ProfileListSummary({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final subscriptionInfo = profile.subscriptionInfo;
    final hasTraffic = subscriptionInfo != null && subscriptionInfo.total > 0;
    final used = hasTraffic
        ? subscriptionInfo.upload + subscriptionInfo.download
        : 0;
    final total = hasTraffic ? subscriptionInfo.total : 0;
    final progress = hasTraffic ? (used / total).clamp(0.0, 1.0) : 0.0;
    final detailStyle = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );

    if (!hasTraffic) {
      return Padding(
        padding: const EdgeInsets.only(top: 5),
        child: _ProfileUpdateSummary(profile: profile, style: detailStyle),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: SoftOsUsageBar(value: progress),
    );
  }
}

class SoftOsUsageBar extends StatelessWidget {
  const SoftOsUsageBar({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final progress = value.clamp(0.0, 1.0);
    final color = switch (progress) {
      >= .95 => surge.semantic.palette.latencyFailed,
      >= .8 => surge.semantic.palette.paused,
      _ => surge.primary,
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(2.5),
      child: LinearProgressIndicator(
        minHeight: 4,
        value: progress,
        color: color,
        borderRadius: BorderRadius.circular(2),
        stopIndicatorRadius: 0,
        trackGap: 0,
        backgroundColor: surge.textSecondary.withValues(alpha: .13),
      ),
    );
  }
}

class _ProfileCombinedSummary extends StatelessWidget {
  const _ProfileCombinedSummary({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final subscriptionInfo = profile.subscriptionInfo!;
    final used = subscriptionInfo.upload + subscriptionInfo.download;
    final trafficText =
        '${used.traffic.show} / ${subscriptionInfo.total.traffic.show}';
    final expireText = subscriptionInfo.expire != 0
        ? DateTime.fromMillisecondsSinceEpoch(
            subscriptionInfo.expire * 1000,
          ).show.toString()
        : context.appLocalizations.neverExpires;
    final style = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    if (profile.lastUpdateDate == null) {
      return _SummaryText(text: '$trafficText · $expireText', style: style);
    }
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) => _SummaryText(
        text:
            '${profile.lastUpdateDate!.getLastUpdateTimeDesc(context)} · $trafficText · $expireText',
        style: style,
      ),
    );
  }
}

class _ProfileUpdateSummary extends StatelessWidget {
  const _ProfileUpdateSummary({required this.profile, required this.style});

  final Profile profile;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (profile.lastUpdateDate == null) {
      return _SummaryText(
        text: profile.type == ProfileType.file
            ? context.appLocalizations.localFile
            : '',
        style: style,
      );
    }
    final prefix = profile.type == ProfileType.file
        ? '${context.appLocalizations.localFile} · '
        : '';
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) {
        return _SummaryText(
          text:
              '$prefix${profile.lastUpdateDate!.getLastUpdateTimeDesc(context)}',
          style: style,
        );
      },
    );
  }
}

class _SummaryText extends StatelessWidget {
  const _SummaryText({required this.text, required this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: null,
      overflow: TextOverflow.clip,
      style: style,
    );
  }
}

class LastUpdateTimeText extends StatelessWidget {
  final DateTime? lastUpdateDate;
  final TextStyle? style;

  const LastUpdateTimeText({
    super.key,
    required this.lastUpdateDate,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    if (lastUpdateDate == null) {
      return Text('', style: style);
    }
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) {
        return Text(
          lastUpdateDate!.getLastUpdateTimeDesc(context),
          style: style,
        );
      },
    );
  }
}
