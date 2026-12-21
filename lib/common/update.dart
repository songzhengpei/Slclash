import 'dart:async';
import 'dart:convert';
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

enum UpdateStatus { current, failed, available, manual, incompatible }

enum UpdateChannel { stable, beta }

const betaUpdateApiUrl =
    'https://api.github.com/repos/$repository/releases?per_page=100';
final _betaTag = RegExp(r'^[0-9]{4}\.[0-9]{2}\.[0-9]{2}-beta$');
const _marker = '<!-- slclash-update-v1 ';

/// Only the official API body may supply a version code. GitHub release and
/// asset timestamps can differ significantly from the Android build time.
int? _boundCode(
  String? body,
  String tag,
  String version,
  String hash,
  UpdateChannel channel,
) {
  if (body == null || !body.contains(_marker)) return null;
  final line = const LineSplitter()
      .convert(body)
      .where((s) => s.startsWith(_marker))
      .single;
  if (!line.endsWith(' -->')) throw const FormatException();
  final map =
      jsonDecode(line.substring(_marker.length, line.length - 4)) as Map;
  final code = map['code'];
  if (map['tag'] != tag ||
      map['version'] != version ||
      map['sha256'] != hash ||
      map['channel'] != channel.name ||
      map['abi'] != 'arm64-v8a' ||
      code is! int ||
      code <= 0 ||
      code > 2100000000) {
    throw const FormatException();
  }
  return code;
}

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

/// Constructed exclusively from the official release response.
final class AndroidUpdateApk {
  const AndroidUpdateApk._(
    this.url,
    this.sha256,
    this.versionName,
    this.code,
    this.crossChannel,
  );
  final int? code;
  final bool crossChannel;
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
  UpdateChannel channel,
  bool cross,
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
  final code = _boundCode(data['body'] as String?, tag, version, hash, channel);
  if ((cross || channel == UpdateChannel.beta) && code == null) return null;
  return AndroidUpdateApk._(url as String, hash, version, code, cross);
}

// Require verification even if an embedding context changes its defaults.
HttpClient createUpdateHttpClient() =>
    HttpClient()..badCertificateCallback = null;

class AndroidUpdates {
  factory AndroidUpdates.forBuild({
    required bool release,
    required String packageName,
    required String environment,
  }) {
    final official = release && packageName == 'com.slclash.app';
    return AndroidUpdates(
      stable: official && environment == 'stable',
      beta: official && environment == 'beta',
    );
  }

  AndroidUpdates({
    Dio? client,
    required this.stable,
    this.beta = false,
    this.launchTimeout = const Duration(seconds: 45),
    this.downloadTimeout = const Duration(minutes: 5),
  }) : _client =
           client ??
           (Dio(BaseOptions(connectTimeout: const Duration(seconds: 8)))
             ..httpClientAdapter = RedirectAdapter(
               IOHttpClientAdapter(createHttpClient: createUpdateHttpClient),
             ));

  final Dio _client;
  final bool stable;
  final bool beta;
  bool get enabled => stable != beta;
  final Duration launchTimeout;
  final Duration downloadTimeout;
  bool _busy = false;

  Future<UpdateCheck> check(
    String installedVersion, {
    int? installedCode,
    bool switchChannel = false,
  }) async {
    const failed = UpdateCheck._(UpdateStatus.failed);
    final host = _releaseTag.firstMatch(installedVersion)?.group(1);
    if (!enabled || (host == '9.9.9') != beta) {
      return const UpdateCheck._(UpdateStatus.manual);
    }
    if (host == null || (installedCode ?? 1) <= 0) return failed;
    final target = beta != switchChannel
        ? UpdateChannel.beta
        : UpdateChannel.stable;
    final isBeta = target == UpdateChannel.beta;
    final api = isBeta ? betaUpdateApiUrl : githubUpdateApiUrl;
    for (final endpoint in [api, ?githubProxyUrl(api)]) {
      final official = endpoint == api;
      try {
        final response = await _client.get<dynamic>(
          endpoint,
          options: Options(
            responseType: ResponseType.json,
            followRedirects: false,
            sendTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
        if (response.statusCode != HttpStatus.ok ||
            response.realUri.toString() != endpoint) {
          continue;
        }
        final body = response.data;
        final Map<String, dynamic> data;
        if (isBeta) {
          if (body is! List) return failed;
          final releases =
              body
                  .whereType<Map<String, dynamic>>()
                  .where(
                    (row) =>
                        row['draft'] == false &&
                        row['prerelease'] == true &&
                        row['tag_name'] is String &&
                        _betaTag.hasMatch(row['tag_name'] as String),
                  )
                  .toList()
                ..sort(
                  (a, b) => (b['tag_name'] as String).compareTo(
                    a['tag_name'] as String,
                  ),
                );
          if (releases.isEmpty) return failed;
          data = releases.first;
        } else {
          if (body is! Map<String, dynamic>) return failed;
          data = body;
        }
        final tag = data['tag_name'];
        if (tag is! String ||
            data['draft'] != false ||
            data['prerelease'] != isBeta ||
            !_matchesReleaseUrl(data['html_url'], '/releases/tag/$tag')) {
          return failed;
        }
        final version = isBeta
            ? '9.9.9'
            : _releaseTag.firstMatch(tag)?.group(1);
        if (version == null || (!isBeta && version == '9.9.9')) return failed;
        if (!switchChannel && !isBeta) {
          final next = version.split('.').map(int.parse).toList();
          final current = host.split('.').map(int.parse).toList();
          var comparison = 0;
          for (var i = 0; i < 3 && comparison == 0; i++) {
            comparison = next[i].compareTo(current[i]);
          }
          if (comparison <= 0) {
            return official
                ? const UpdateCheck._(UpdateStatus.current)
                : failed;
          }
        }
        if (!official) return UpdateCheck._(UpdateStatus.manual, tag: tag);
        final AndroidUpdateApk? apk;
        try {
          apk = _selectApk(data, tag, version, target, switchChannel);
        } catch (_) {
          return failed;
        }
        if (apk?.code != null) {
          if (installedCode == null) return failed;
          if (apk!.code! <= installedCode) {
            return UpdateCheck._(
              switchChannel ? UpdateStatus.incompatible : UpdateStatus.current,
              tag: tag,
            );
          }
        }
        return UpdateCheck._(
          apk == null ? UpdateStatus.manual : UpdateStatus.available,
          tag: tag,
          body: data['body'] is String
              ? (data['body'] as String).split(_marker).first
              : null,
          apk: apk,
        );
      } catch (_) {
        // Do not surface HTTP response bodies or grant a mirror install authority.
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
    if (!enabled ||
        (apk.versionName == '9.9.9') != (beta != apk.crossChannel)) {
      return UpdateInstallOutcome.rejected;
    }
    if (_busy) return UpdateInstallOutcome.busy;
    _busy = true;
    File? pending;
    var expired = false;
    final deadline = Timer(downloadTimeout, () {
      if (cancel.isCancelled) return;
      expired = true;
      cancel.cancel();
    });
    UpdateInstallOutcome stopped() =>
        expired ? UpdateInstallOutcome.failed : UpdateInstallOutcome.cancelled;
    try {
      if (cancel.isCancelled) return stopped();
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
        if (cancel.isCancelled) return stopped();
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
          if (cancel.isCancelled) return stopped();
          continue;
        }
        if (cancel.isCancelled) return stopped();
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
      return cancel.isCancelled ? stopped() : UpdateInstallOutcome.failed;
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
