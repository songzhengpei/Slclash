part of 'media_check.dart';

class _MediaCheckControlCard extends StatelessWidget {
  final bool loadFailed;

  const _MediaCheckControlCard({
    required this.loadFailed,
    required this.profiles,
    required this.profile,
    required this.filter,
    required this.loading,
    required this.checking,
    required this.paused,
    required this.targetCount,
    required this.cachedCount,
    required this.runningCount,
    required this.concurrency,
    required this.summary,
    required this.observing,
    required this.observeIntervalLabel,
    required this.healthSampling,
    required this.progress,
    required this.onProfileChanged,
    required this.onFilterChanged,
    required this.onConcurrencyChanged,
    required this.onStart,
    required this.onCancel,
    required this.onObservingChanged,
    required this.onObserveIntervalTap,
    required this.onSummaryFilterChanged,
  });

  final List<Profile> profiles;
  final Profile profile;
  final _MediaCheckFilter filter;
  final bool loading;
  final bool checking;
  final bool paused;
  final int targetCount;
  final int cachedCount;
  final int runningCount;
  final int concurrency;
  final _MediaCheckSummary summary;
  final bool observing;
  final String observeIntervalLabel;
  final bool healthSampling;
  final double progress;
  final ValueChanged<Profile>? onProfileChanged;
  final ValueChanged<_MediaCheckFilter>? onFilterChanged;
  final ValueChanged<int>? onConcurrencyChanged;
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final ValueChanged<bool> onObservingChanged;
  final VoidCallback? onObserveIntervalTap;
  final ValueChanged<_MediaCheckFilter>? onSummaryFilterChanged;

  @override
  Widget build(BuildContext context) {
    return _buildR39(context);
  }
}
