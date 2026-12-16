part of 'media_check_data.dart';

/// Captured before listing or probing. Same-source refreshes intentionally
/// retain history by exact leaf name, even if the provider replaced its
/// endpoint. Editing the URL, deletion and restore rotate the opaque owner.
final class MediaProfileSource {
  MediaProfileSource._(this._home, this.profileId, this.owner);

  final String _home;
  final int profileId;
  final String owner;

  static final _valid = RegExp(r'^[0-9a-f]{32}$');

  /// Never generate a replacement for an unacknowledged runtime identity.
  static Future<MediaProfileSource?> runtime(int id, String? owner) async {
    if (owner == null || !_valid.hasMatch(owner)) return null;
    final source = MediaProfileSource._(await appPath.homeDirPath, id, owner);
    return await source.isCurrent() ? source : null;
  }

  /// An inactive profile can be used before its first activation. Materialize
  /// its identity via the same source gate as settings, before opening Go.
  static Future<MediaProfileSource?> offline(int id) async {
    try {
      final home = await appPath.homeDirPath;
      final owner = await captureProfileOwner(home, id);
      return MediaProfileSource._(home, id, owner);
    } catch (_) {
      return null;
    }
  }

  bool matches(MediaProfileSource? other) =>
      other?.profileId == profileId && other?.owner == owner;

  Future<bool> isCurrent() async => await _guard(() async => true) == true;

  // Never acquire a source gate across Go calls. The final owner check
  // and preferences write share a gate with URL edits, deletion and restore.
  Future<T?> _guard<T>(Future<T> Function() task) =>
      profileSourceMutationOwner.readCommitted<T?>(profileId, () async {
        try {
          await requireSettledProfileSource(_home, profileId);
          final marker = profileOwnerFile(_home, profileId);
          if (await marker.readAsString() != owner) return null;
        } catch (_) {
          return null;
        }
        return task();
      });
}
