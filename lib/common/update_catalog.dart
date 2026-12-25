part of 'update.dart';

const _releaseRoot = 'https://github.com/$repository/releases';
const _listApi =
    'https://api.github.com/repos/$repository/releases?per_page=50';
const _betaVersion = '9.9.9';
final _betaTag = RegExp(r'^\d{4}\.\d{2}\.\d{2}-beta$');
final _codeLine = RegExp(
  r'^Android versionCode: ([1-9]\d{0,9})$',
  multiLine: true,
);

/// The build number must come from the finished arm64 APK. Flutter adjusts
/// split APK codes, and GitHub publication time is not an Android version.
int? _releaseCode(String? body) {
  if (body == null) return null;
  final lines = _codeLine.allMatches(body.replaceAll('\r', ''));
  return lines.length == 1 ? int.tryParse(lines.single[1]!) : null;
}

int _compareVersions(String a, String b) {
  final from = a.split('.').map(int.parse).toList();
  final to = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final diff = from[i].compareTo(to[i]);
    if (diff != 0) return diff;
  }
  return 0;
}

class _Catalog {
  _Catalog(this.client, this.stable, this.host, this.installedCode);

  final Dio client;
  final bool stable;
  final String host;
  final int? installedCode;

  Future<Object?> _get(String url, ResponseType type) async {
    try {
      final response = await client.get<Object>(
        url,
        options: Options(
          responseType: type,
          followRedirects: false,
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      if (response.statusCode == HttpStatus.ok &&
          response.realUri.toString() == url) {
        return response.data;
      }
    } catch (_) {
      // Never send raw request errors or signed redirect URLs to the UI.
    }
    return null;
  }

  Future<UpdateCheck> check() async {
    final data = await _get(
      stable ? githubUpdateApiUrl : _listApi,
      ResponseType.json,
    );
    if (stable && data is Map<String, dynamic>) return _select([data]);
    if (!stable && data is List && data.isNotEmpty) {
      final releases = data.whereType<Map<String, dynamic>>().toList();
      if (!releases.any((r) => r['prerelease'] == false)) {
        final latest = await _get(githubUpdateApiUrl, ResponseType.json);
        if (latest is Map<String, dynamic>) releases.add(latest);
      }
      return _select(releases);
    }

    // GitHub rate limits anonymous API traffic on shared egress addresses.
    // Use only first-party HTTPS pages for the release and asset digest.
    final page = await _get(_releaseRoot, ResponseType.plain);
    if (page is! String) return const UpdateCheck._(UpdateStatus.failed);
    final records = _pageReleases(page);
    return _select(records, fromPage: true);
  }

  Future<UpdateCheck> _select(
    List<Map<String, dynamic>> releases, {
    bool fromPage = false,
  }) async {
    final candidates = <bool, UpdateCheck>{};
    var recognized = false;
    var incomplete = false;
    for (final r in releases) {
      final tag = r['tag_name'];
      if (tag is! String ||
          r['draft'] != false ||
          !_matchesReleaseUrl(r['html_url'], '/releases/tag/$tag')) {
        continue;
      }
      final beta = _betaTag.hasMatch(tag);
      if (r['prerelease'] != beta || (stable && beta)) continue;
      final version = beta
          ? _betaVersion
          : _releaseTag.firstMatch(tag)?.group(1);
      if (version == null || (!beta && version == _betaVersion)) continue;
      recognized = true;
      final body = r['body'] is String ? r['body'] as String : null;
      final code = _releaseCode(body);
      if (stable && _compareVersions(version, host) <= 0) continue;
      if (code != null && installedCode != null && code <= installedCode!) {
        continue;
      }
      if (!stable && code == null) {
        // Releases predating the first updatable Beta do not advertise a
        // versionCode. Never infer eligibility from 9.9.9 or a tag date.
        continue;
      }
      final best = candidates[beta]?.apk;
      if (best != null && (best.versionCode ?? 0) >= (code ?? 0)) continue;
      // The REST API may omit a digest for an older upload. Only the exact
      // official asset row can supply it, never a download mirror.
      final assets = r['assets'];
      final missingDigest =
          assets is List &&
          assets.length == 1 &&
          assets.single is Map &&
          assets.single['digest'] == null;
      if (fromPage || missingDigest) {
        final fragment = await _get(
          '$_releaseRoot/expanded_assets/$tag',
          ResponseType.plain,
        );
        if (fragment is String) {
          final rows = _pageAssets(fragment, tag);
          if (fromPage) {
            r['assets'] = rows;
          } else if (rows.length == 1) {
            r['assets'] = [
              {...assets.single as Map, 'digest': rows.single['digest']},
            ];
          }
        }
      }
      final apk = _selectApk(r, tag, version, code);
      if (apk == null) {
        incomplete = true;
        continue;
      }
      candidates[beta] = UpdateCheck._(
        UpdateStatus.available,
        tag: tag,
        apk: apk,
        body: body,
      );
    }
    if (candidates.isEmpty) {
      if (incomplete) return const UpdateCheck._(UpdateStatus.manual);
      return UpdateCheck._(
        recognized ? UpdateStatus.current : UpdateStatus.failed,
      );
    }
    final choices = candidates.values.toList()
      ..sort(
        (a, b) => (b.apk!.versionCode ?? 0).compareTo(a.apk!.versionCode ?? 0),
      );
    final first = choices.first;
    return UpdateCheck._(
      UpdateStatus.available,
      tag: first.tag,
      body: first.body,
      apk: first.apk,
      alternative: choices.length > 1 ? choices.last : null,
    );
  }
}

// Each entry must bind a release link, its own release notes and its own
// expanded-assets fragment. Changes to GitHub markup fail closed.
List<Map<String, dynamic>> _pageReleases(String html) {
  final entries = <Map<String, dynamic>>[];
  final sections = RegExp(
    r'<section id="release-([^"]+)"[^>]*>(.*?)</section>',
    dotAll: true,
  );
  for (final section in sections.allMatches(html)) {
    final tag = section[1]!;
    if (!_releaseTag.hasMatch(tag) && !_betaTag.hasMatch(tag)) continue;
    final content = section[2]!;
    final header = content.split('data-test-selector="body-content"').first;
    if (!header.contains('href="/$repository/releases/tag/$tag"') ||
        !content.contains('src="$_releaseRoot/expanded_assets/$tag"') ||
        header.contains('>Draft<')) {
      continue;
    }
    final notes = RegExp(
      r'data-test-selector="body-content"[^>]*>(.*?)</div>',
      dotAll: true,
    ).firstMatch(content)?[1];
    entries.add({
      'tag_name': tag,
      'html_url': '$_releaseRoot/tag/$tag',
      'draft': false,
      'prerelease': header.contains('>Pre-release<'),
      'body': notes?.replaceAll(RegExp(r'<[^>]*>'), '\n'),
    });
  }
  return entries;
}

List<Map<String, dynamic>> _pageAssets(String html, String tag) {
  final name = 'SlClash-$tag-arm64-v8a.apk';
  final path = '/$repository/releases/download/$tag/$name';
  final items = RegExp(r'<li\b[^>]*>(.*?)</li>', dotAll: true);
  final assets = <Map<String, dynamic>>[];
  for (final item in items.allMatches(html)) {
    final content = item[1]!;
    if (!content.contains('href="$path"')) continue;
    final hashes = RegExp(
      r'>\s*(sha256:[a-fA-F0-9]{64})\s*<',
    ).allMatches(content);
    assets.add({
      'name': name,
      'state': 'uploaded',
      'browser_download_url': 'https://github.com$path',
      'digest': hashes.length == 1 ? hashes.single[1] : null,
    });
  }
  return assets;
}
