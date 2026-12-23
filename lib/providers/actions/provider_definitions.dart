part of '../action.dart';

bool hasExternalProviderDefinitions(ClashConfig config) {
  return config.proxyProviders.isNotEmpty || config.ruleProviders.isNotEmpty;
}

({bool external, bool proxy}) parseProfileProviderDefinitions(String source) {
  final document = loadYaml(source);
  if (document is! YamlMap) return (external: false, proxy: false);

  bool hasEntries(String key) {
    final value = document[key];
    return value is Map && value.isNotEmpty;
  }

  final proxy = hasEntries('proxy-providers');
  final rule = hasEntries('rule-providers');
  return (external: proxy || rule, proxy: proxy);
}

String _profileBytesFingerprint(Uint8List bytes) => sha256.convert(bytes).toString();

Future<({bool external, bool proxy})> readProfileProviderDefinitions(
  int profileId,
) async {
  final profilePath = await appPath.getProfilePath(profileId.toString());
  final source = await File(profilePath).readAsString();
  return compute(parseProfileProviderDefinitions, source);
}
