import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:path/path.dart' as p;
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/redirect_adapter.dart';

part 'update_catalog.dart';

const githubUpdateApiUrl =
    'https://api.github.com/repos/$repository/releases/latest';
const githubProxyPrefix = 'https://gh-proxy.com/';

String? githubProxyUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return null;
  if (uri.host != 'github.com' && uri.host != 'api.github.com') return null;
  return '$githubProxyPrefix$url';
}

List<String> githubReleaseDownloadUrls(
  String officialUrl, {
  bool preferOfficial = false,
}) {
  final mirrorUrl = githubProxyUrl(officialUrl);
  return preferOfficial
      ? [officialUrl, ?mirrorUrl]
      : [?mirrorUrl, officialUrl];
}

String? githubAssetSha256(Object? digest) {
  final value = digest is String ? digest.trim().toLowerCase() : null;
  if (value == null || !value.startsWith('sha256:')) return null;
  final hash = value.substring('sha256:'.length);
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return null;
  return hash;
}

Future<bool> fileMatchesSha256(String path, String expectedSha256) async {
  final actual = await sha256.bind(File(path).openRead()).first;
  return actual.toString().toLowerCase() == expectedSha256.toLowerCase();
}

enum UpdateStatus { current, failed, available, manual }

enum UpdateInstallOutcome {
  launched,
  permissionRequired,
  rejected,
  unavailable,
  failed,
  cancelled,
  busy,
}

final class UpdateCheck {
  const UpdateCheck._(
    this.status, {
    this.tag = '',
    this.body,
    this.apk,
    this.alternative,
  });
  final UpdateCheck? alternative;
  final UpdateStatus status;
  final String tag;
  final String? body;
  final AndroidUpdateApk? apk;
}

/// Constructed exclusively from the official release response.
final class AndroidUpdateApk {
  const AndroidUpdateApk._(
    this.url,
    this.sha256,
    this.versionName,
    this.versionCode,
    this.size,
    this.assetId,
  );
  final int? versionCode;
  final int? size;
  final int? assetId;
  final String url;
  final String sha256;
  final String versionName;
}

final _releaseTag = RegExp(r'^v?([0-9]+\.[0-9]+\.[0-9]+)$');

bool _matchesReleaseUrl(Object? value, String suffix) {
  const prefix = 'https://github.com/$repository';
  return value is String &&
      value.length == prefix.length + suffix.length &&
      value.substring(0, prefix.length).toLowerCase() == prefix.toLowerCase() &&
      value.endsWith(suffix);
}

AndroidUpdateApk? _selectApk(
  Map<String, dynamic> data,
  String tag,
  String version,
  int? code,
) {
  final assets = data['assets'];
  if (assets is! List) return null;
  final name = 'SlClash-$tag-arm64-v8a.apk';
  final matches = assets.whereType<Map>().where((a) => a['name'] == name);
  if (matches.length != 1) return null;
  final asset = matches.single;
  final url = asset['browser_download_url'];
  final hash = githubAssetSha256(asset['digest']);
  if (hash == null ||
      asset['state'] != 'uploaded' ||
      !_matchesReleaseUrl(url, '/releases/download/$tag/$name')) {
    return null;
  }
  final size = asset['size'];
  final id = asset['id'];
  if (size != null && (size is! int || size <= 0 || size > _maxApkSize)) {
    return null;
  }
  return AndroidUpdateApk._(
    url as String,
    hash,
    version,
    code,
    size as int?,
    id is int && id > 0 ? id : null,
  );
}

// Require verification even if an embedding context changes its defaults.
HttpClient createUpdateHttpClient() =>
    HttpClient()..badCertificateCallback = null;

const _maxApkSize = 160 * 1024 * 1024;

class AndroidUpdates {
  AndroidUpdates({
    Dio? client,
    required this.stable,
    this.installedCode,
    this.launchTimeout = const Duration(seconds: 45),
  }) : _client =
           client ??
           (Dio(BaseOptions(connectTimeout: const Duration(seconds: 8)))
             ..httpClientAdapter = RedirectAdapter(
               IOHttpClientAdapter(createHttpClient: createUpdateHttpClient),
             ));

  final Dio _client;
  final bool stable;
  final int? installedCode;
  final Duration launchTimeout;
  bool _busy = false;

  Future<UpdateCheck> check(String installedVersion) async {
    final host = _releaseTag.firstMatch(installedVersion)?.group(1);
    if (host == null) return const UpdateCheck._(UpdateStatus.failed);
    if (stable == (host == _betaVersion) ||
        (!stable && (installedCode ?? 0) <= 0)) {
      return const UpdateCheck._(UpdateStatus.manual);
    }
    try {
      return await _Catalog(_client, stable, host, installedCode).check();
    } catch (_) {
      return const UpdateCheck._(UpdateStatus.failed);
    }
  }

  Future<UpdateInstallOutcome> install({
    required AndroidUpdateApk apk,
    required Directory cache,
    required CancelToken cancel,
    required Future<UpdateInstallOutcome> Function(String, AndroidUpdateApk)
    launch,
    ProgressCallback? onReceiveProgress,
    bool preferOfficial = false,
  }) async {
    if ((stable && apk.versionName == _betaVersion) ||
        (!stable && (installedCode == null || apk.versionCode == null)) ||
        (apk.versionCode != null && apk.versionCode! <= (installedCode ?? 0))) {
      return UpdateInstallOutcome.rejected;
    }
    if (_busy) return UpdateInstallOutcome.busy;
    _busy = true;
    File? pending;
    var expired = false;
    UpdateInstallOutcome cancelled() =>
        expired ? UpdateInstallOutcome.failed : UpdateInstallOutcome.cancelled;
    final deadline = Timer(const Duration(minutes: 6), () {
      expired = true;
      cancel.cancel();
    });
    try {
      if (cancel.isCancelled) return UpdateInstallOutcome.cancelled;
      final directory = Directory(p.join(cache.path, 'updates'));
      await directory.create();
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return UpdateInstallOutcome.rejected;
      }
      await _cleanOldDownloads(directory);
      final random = Random.secure();
      final id = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final file = File(p.join(directory.path, 'download-$id.apk'));
      await file.create(exclusive: true);
      pending = file;
      final api = apk.assetId == null
          ? null
          : 'https://api.github.com/repos/$repository/releases/assets/${apk.assetId}';
      for (final url in [
        ...githubReleaseDownloadUrls(apk.url, preferOfficial: preferOfficial),
        ?api,
      ]) {
        if (cancel.isCancelled) return cancelled();
        final attempt = CancelToken();
        unawaited(cancel.whenCancel.then((_) => attempt.cancel()));
        // A slow trickle must not consume the entire budget on the first route.
        final limit = Timer(const Duration(minutes: 2), () => attempt.cancel());
        try {
          onReceiveProgress?.call(0, apk.size ?? -1);
          final response = await _client.download(
            url,
            file.path,
            cancelToken: attempt,
            onReceiveProgress: (received, total) {
              final maximum = apk.size ?? _maxApkSize;
              if (received > maximum || total > maximum) {
                attempt.cancel();
                return;
              }
              onReceiveProgress?.call(received, apk.size ?? total);
            },
            options: Options(
              headers: {if (url == api) 'Accept': 'application/octet-stream'},
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
            ),
          );
          if (attempt.isCancelled ||
              response.statusCode != HttpStatus.ok ||
              (apk.size != null && await file.length() != apk.size) ||
              !await fileMatchesSha256(file.path, apk.sha256)) {
            continue;
          }
        } catch (_) {
          if (cancel.isCancelled) return cancelled();
          continue;
        } finally {
          limit.cancel();
        }
        if (cancel.isCancelled) return cancelled();
        // The plugin claims this file under a unique name. Never reuse the
        // claimed path or convert an ambiguous install response into a retry.
        deadline.cancel();
        try {
          return await launch(file.path, apk).timeout(
            launchTimeout,
            onTimeout: () => UpdateInstallOutcome.unavailable,
          );
        } catch (_) {
          // A channel error can arrive after Android started the installer.
          return UpdateInstallOutcome.unavailable;
        }
      }
      return UpdateInstallOutcome.failed;
    } catch (_) {
      return cancel.isCancelled
          ? UpdateInstallOutcome.cancelled
          : UpdateInstallOutcome.failed;
    } finally {
      deadline.cancel();
      try {
        await pending?.delete();
      } on FileSystemException {
        // The native plugin or Dio may already have moved or removed it.
      }
      _busy = false;
    }
  }

  Future<void> _cleanOldDownloads(Directory directory) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 1));
    final owned = RegExp(r'^(verified|download)-[0-9a-f-]+\.apk$');
    try {
      await for (final file in directory.list(followLinks: false)) {
        if (file is File &&
            owned.hasMatch(p.basename(file.path)) &&
            (await file.lastModified()).isBefore(cutoff)) {
          await file.delete();
        }
      }
    } on FileSystemException {
      // Cleanup is best effort and cannot authorize or reject an update.
    }
  }
}
