part of 'state.dart';

/// Taps are a transient visual projection only. SharedState, the profile
/// database, and every setup request read the acknowledged map directly.
final selectionPreviewProvider =
    NotifierProvider<SelectionPreview, Map<String, String>>(SelectionPreview.new);

/// Native success remains authoritative if the SQLite mirror is unavailable.
final unmirroredSelectionsProvider =
    NotifierProvider<SelectionPreview, Map<String, String>>(SelectionPreview.new);

/// A degraded document owns its own in-memory baseline, even when empty.
/// A rejected newer tap reveals this baseline without changing recovery data.
final runtimeSelectionsProvider =
    NotifierProvider<RuntimeSelections, Map<String, String>?>(RuntimeSelections.new);

class RuntimeSelections extends Notifier<Map<String, String>?> {
  @override
  Map<String, String>? build() => null;

  void replace(Map<String, String>? choices) => state = choices;

  void show(String group, String choice) => state = {...?state, group: choice};
}

class SelectionPreview extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  void show(String group, String choice) => state = {...state, group: choice};

  /// A bounded attempt always ends its own preview, even if neither the
  /// receipt nor its snapshot arrived. A newer tap owns a different preview.
  bool finish(String group, {required bool current, required bool latest}) {
    if (!current || !latest) return false;
    clear(group);
    return true;
  }

  void clear([String? group]) {
    if (group == null) {
      state = const {};
    } else if (state.containsKey(group)) {
      state = Map.of(state)..remove(group);
    }
  }
}
