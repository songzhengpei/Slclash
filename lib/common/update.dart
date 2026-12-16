import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:path/path.dart' as p;
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/redirect_adapter.dart';

const githubUpdateApiUrl =
    'https://api.github.com/repos/$repository/releases/latest';
const githubProxyPrefix = 'https://gh-proxy.com/';

String? githubProxyUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return null;
  if (uri.host != 'github.com' && uri.host != 'api.github.com') return null;
  return '$githubProxyPrefix$url';
}

List<String> githubReleaseDownloadUrls(String officialUrl) {
  final mirrorUrl = githubProxyUrl(officialUrl);
  return [?mirrorUrl, officialUrl];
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

const officialReleasesPage = 'https://github.com/$repository/releases/latest';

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
  const UpdateCheck._(this.status, {this.tag = '', this.body, this.apk});
  final UpdateStatus status;
  final String tag;
  final String? body;
  final AndroidUpdateApk? apk;
}

/// Constructed exclusively from the official stable release response.
final class AndroidUpdateApk {
  const AndroidUpdateApk._(this.url, this.sha256, this.versionName);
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
  return AndroidUpdateApk._(url as String, hash, version);
}

// Require verification even if an embedding context changes its defaults.
HttpClient createUpdateHttpClient() =>
    HttpClient()..badCertificateCallback = null;

class AndroidUpdates {
  AndroidUpdates({
    Dio? client,
    required this.stable,
    this.launchTimeout = const Duration(seconds: 45),
  }) : _client =
           client ??
           (Dio(BaseOptions(connectTimeout: const Duration(seconds: 8)))
             ..httpClientAdapter = RedirectAdapter(
               IOHttpClientAdapter(createHttpClient: createUpdateHttpClient),
             ));

  final Dio _client;
  final bool stable;
  final Duration launchTimeout;
  bool _busy = false;

  Future<UpdateCheck> check(String installedVersion) async {
    const failed = UpdateCheck._(UpdateStatus.failed);
    final host = _releaseTag.firstMatch(installedVersion)?.group(1);
    // Beta uses the production package name with a reserved version.
    if (!stable || host == '9.9.9') {
      return const UpdateCheck._(UpdateStatus.manual);
    }
    if (host == null) return failed;
    for (final endpoint in [
      githubUpdateApiUrl,
      ?githubProxyUrl(githubUpdateApiUrl),
    ]) {
      final official = endpoint == githubUpdateApiUrl;
      try {
        final response = await _client.get<Map<String, dynamic>>(
          endpoint,
          options: Options(
            responseType: ResponseType.json,
            followRedirects: false,
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
        final data = response.data;
        if (response.statusCode != HttpStatus.ok ||
            response.realUri.toString() != endpoint ||
            data == null) {
          continue;
        }
        final tag = data['tag_name'];
        if (tag is! String ||
            data['draft'] != false ||
            data['prerelease'] != false ||
            !_matchesReleaseUrl(data['html_url'], '/releases/tag/$tag')) {
          return failed;
        }
        final version = _releaseTag.firstMatch(tag)?.group(1);
        if (version == null || version == '9.9.9') return failed;
        final next = version.split('.').map(int.parse).toList();
        final current = host.split('.').map(int.parse).toList();
        var comparison = 0;
        for (var i = 0; i < 3 && comparison == 0; i++) {
          comparison = next[i].compareTo(current[i]);
        }
        if (comparison <= 0) {
          return official ? const UpdateCheck._(UpdateStatus.current) : failed;
        }
        // A mirror may hint at a newer version. Its notes, digest and download
        // URLs must never reach the installer or an automatic prompt.
        final apk = official ? _selectApk(data, tag, version) : null;
        return UpdateCheck._(
          apk == null ? UpdateStatus.manual : UpdateStatus.available,
          tag: tag,
          body: official && data['body'] is String
              ? data['body'] as String
              : null,
          apk: apk,
        );
      } catch (_) {
        // Never propagate a raw HTTP error into safeRun or diagnostics.
      }
    }
    return failed;
  }

  Future<UpdateInstallOutcome> install({
    required AndroidUpdateApk apk,
    required Directory cache,
    required CancelToken cancel,
    required Future<UpdateInstallOutcome> Function(String, AndroidUpdateApk)
    launch,
    ProgressCallback? onReceiveProgress,
  }) async {
    if (!stable || apk.versionName == '9.9.9') {
      return UpdateInstallOutcome.rejected;
    }
    if (_busy) return UpdateInstallOutcome.busy;
    _busy = true;
    File? pending;
    final deadline = Timer(const Duration(minutes: 5), () => cancel.cancel());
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
      for (final url in githubReleaseDownloadUrls(apk.url)) {
        if (cancel.isCancelled) return UpdateInstallOutcome.cancelled;
        try {
          final response = await _client.download(
            url,
            file.path,
            cancelToken: cancel,
            onReceiveProgress: onReceiveProgress,
            options: Options(
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );
          if (response.statusCode != HttpStatus.ok ||
              !await fileMatchesSha256(file.path, apk.sha256)) {
            continue;
          }
        } catch (_) {
          if (cancel.isCancelled) return UpdateInstallOutcome.cancelled;
          continue;
        }
        if (cancel.isCancelled) return UpdateInstallOutcome.cancelled;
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
