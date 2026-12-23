part of 'state.dart';

final activeOverrideScopeProvider = Provider.autoDispose<String?>((ref) {
  final id = ref.watch(currentProfileProvider.select((p) => p?.id));
  if (id == null) return null;
  final scope = ref.watch(effectiveConfigProvider.select((v) => v.value?.scopeKey));
  if (scope != null && scope.startsWith('$id:')) return scope;
  final owner = ref.watch(overrideScopeProvider).asData?.value;
  return owner != null && owner.startsWith('$id:') ? owner : null;
});

final effectiveModeProvider = Provider.autoDispose<Mode>((ref) {
  final edits = ref.watch(configOverridesProvider);
  final id = ref.watch(currentProfileProvider.select((p) => p?.id));
  final hasLocal = id != null && edits.profiles.keys.any((key) => key.startsWith('$id:'));
  final local = hasLocal ? edits.profiles[ref.watch(activeOverrideScopeProvider)] : null;
  final explicit = local?.patchMap?['mode'] ?? local?.fields['mode'] ?? edits.global['mode'];
  final effective = id == null || explicit != null ? null : ref.watch(effectiveConfigProvider).value;
  final scope = effective?.scopeKey;
  final resolved = scope == null || scope.startsWith('$id:') ? effective?.resolved['mode'] : null;
  return switch ((explicit ?? resolved)?.toString().toLowerCase()) {
    'rule' => Mode.rule,
    'global' => Mode.global,
    'direct' => Mode.direct,
    _ => defaultClashConfig.mode,
  };
});

final effectiveMixedPortProvider = Provider.autoDispose<int>((ref) {
  void committed() {
    if (ref.mounted) ref.invalidateSelf();
  }

  settingsRuntimeRecord.addListener(committed);
  ref.onDispose(() => settingsRuntimeRecord.removeListener(committed));
  final running = runtimeMixedPort(settingsRuntimeRecord.value?.yaml);
  if (running != null && running > 0) return running;

  final edits = ref.watch(configOverridesProvider);
  final id = ref.watch(currentProfileProvider.select((p) => p?.id));
  final hasLocal = id != null && edits.profiles.keys.any((key) => key.startsWith('$id:'));
  final local = hasLocal ? edits.profiles[ref.watch(activeOverrideScopeProvider)] : null;
  final port = local?.patchMap?['mixed-port'] ?? local?.fields['mixed-port'] ?? edits.global['mixed-port'];
  if (port is int && port > 0) return port;
  // Zero means automatic allocation. Use the synthesized port after avoidance.
  if (id != null) {
    final preview = ref.watch(effectiveConfigProvider).value;
    final scope = preview?.scopeKey;
    final selected = preview?.resolved['mixed-port'];
    if ((scope == null || scope.startsWith('$id:')) && selected is int && selected > 0) {
      return selected;
    }
  }
  return defaultMixedPort;
});

final modeAndPortProvider = Provider.autoDispose((ref) => (
  ref.watch(effectiveModeProvider),
  ref.watch(effectiveMixedPortProvider),
));
