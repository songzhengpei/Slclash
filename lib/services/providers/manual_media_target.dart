import 'package:fl_clash/common/media_check_data.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/providers/media_probe_batch.dart';
import 'package:fl_clash/services/settings/settings_runtime.dart';
import 'package:riverpod/riverpod.dart';

/// A selected inactive subscription may only resolve its own file and providers.
/// A running subscription needs both its activation and applied YAML.
Future<MediaProbeBatch?> openManualMediaTarget({
  required ProviderContainer container,
  required int profileId,
  bool Function()? isListing,
}) async {
  if (isListing?.call() == false) return null;
  final proxies = container.read(proxiesActionProvider.notifier);
  final activation = proxies.captureRuntimeProfileIdentity();
  final record = settingsRuntimeRecord.value;
  final runtime =
      activation != null &&
      activation.profileId == profileId &&
      proxies.isRuntimeIdentityActive(activation);
  if (runtime && record?.config.currentProfileId != profileId) return null;
  // An acknowledged runtime with no matching activation is in transition.
  if (!runtime && record?.config.currentProfileId == profileId) return null;
  final lifecycle = container
      .read(setupActionProvider.notifier)
      .lifecycleGeneration;
  final profile = container
      .read(profilesProvider)
      .where((p) => p.id == profileId)
      .firstOrNull;
  if (profile == null) return null;
  bool current() {
    if (isListing?.call() == false ||
        !identical(proxies, container.read(proxiesActionProvider.notifier)) ||
        !identical(record, settingsRuntimeRecord.value) ||
        lifecycle !=
            container.read(setupActionProvider.notifier).lifecycleGeneration ||
        activation != proxies.captureRuntimeProfileIdentity()) {
      return false;
    }
    final latest = container
        .read(profilesProvider)
        .where((p) => p.id == profileId)
        .firstOrNull;
    return latest != null &&
        profile.lastUpdateDate == latest.lastUpdateDate &&
        profile.url == latest.url &&
        (activation != null &&
                activation.profileId == profileId &&
                proxies.isRuntimeIdentityActive(activation)) ==
            runtime;
  }

  final source = runtime
      ? await MediaProfileSource.runtime(profileId, record?.profileOwner)
      : await MediaProfileSource.offline(profileId);
  if (source == null || !current()) return null;
  return openReadyManualMediaBatch(
    source: source,
    core: coreController,
    ensureReady: () =>
        container.read(coreActionProvider.notifier).ensureCoreReady(),
    isCurrent: current,
    runtimeYaml: runtime ? record!.yaml : null,
    offlineProfileId: runtime ? null : profileId,
  );
}

/// Only manual requests may prepare a cold core. CoreAction shares concurrent
/// readiness calls. IPC alone is not evidence that offline parsing is ready.
/// No profile application, listener start or network probe happens here.
Future<MediaProbeBatch?> openReadyManualMediaBatch({
  MediaProfileSource? source,
  required CoreController core,
  required Future<bool> Function() ensureReady,
  required bool Function() isCurrent,
  String? runtimeYaml,
  int? offlineProfileId,
  Duration timeout = const Duration(seconds: 15),
}) async {
  if (!isCurrent()) return null;
  if (!core.isCompleted || runtimeYaml == null) {
    try {
      if (!await ensureReady().timeout(timeout) ||
          !core.isCompleted ||
          !isCurrent()) {
        return null;
      }
    } catch (_) {
      return null;
    }
  }
  return MediaProbeBatch.open(
    source: source,
    core: core,
    isCurrent: isCurrent,
    runtimeYaml: runtimeYaml,
    offlineProfileId: offlineProfileId,
  );
}
