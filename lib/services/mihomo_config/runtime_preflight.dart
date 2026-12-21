import 'runtime_document.dart';
import 'runtime_edits.dart';
import 'runtime_accounts.dart';
import 'runtime_packets.dart';
import 'structural_config_diff.dart';

class StaleDraft implements Exception {}

class InvalidDraft implements Exception {
  const InvalidDraft(this.ordinal, this.field);
  final int ordinal;
  final String field;
}

/// Validate one materialization at a time. A global edit must survive both
/// the other profiles' sources and their higher-priority local edits.
Future<void> preflightProfiles({
  required List<int> profiles,
  required int active,
  required RuntimeDocument original,
  required Future<RuntimeDocument> Function(int id) materialize,
  required Future<String> Function(Document submitted) validate,
  required Future<bool> Function(int id, String scope, String version) current,
  required Future<bool> Function(List<int> ordinals) acceptUnverified,
}) async {
  if (!profiles.contains(active)) throw StaleDraft();
  final checked = <int, (String, String)>{};
  final skipped = <int>[];
  for (final (i, id) in profiles.indexed) {
    try {
      final preview = await materialize(id);
      final input = preview.input;
      if (id == active &&
          (input.scope != original.input.scope ||
              input.version != original.input.version ||
              !deepConfigEquals(preview.inherited, original.inherited))) {
        throw StaleDraft();
      }
      await validatePreview(preview, i + 1, validate);
      checked[id] = (input.scope, input.version!);
    } on StaleDraft {
      rethrow;
    } on InvalidDraft {
      rethrow;
    } on UnverifiedScript {
      if (id == active) throw StaleDraft();
      skipped.add(i + 1);
    } on FormatException catch (e) {
      final key = e.message.split(' · ').last;
      throw InvalidDraft(
        i + 1,
        const {
              'mixed-port',
              'dns.listen',
              'external-controller',
              'socks-port',
              'redir-port',
              'tproxy-port',
              'port',
            }.contains(key)
            ? key
            : 'config',
      );
    } catch (_) {
      throw InvalidDraft(i + 1, 'config');
    }
  }
  if (skipped.isNotEmpty && !await acceptUnverified(skipped)) {
    throw const UnverifiedScript();
  }
  for (final item in checked.entries) {
    if (!await current(item.key, item.value.$1, item.value.$2)) {
      throw StaleDraft();
    }
  }
}

Future<void> validatePreview(
  RuntimeDocument preview,
  int ordinal,
  Future<String> Function(Document) validate,
) async {
  final input = preview.input;
  if (input.version == null || input.parts == null) {
    throw InvalidDraft(ordinal, 'source');
  }
  if (preview.conflicts.isNotEmpty) {
    throw InvalidDraft(ordinal, 'conflict');
  }
  final invalidAuth = authenticationIssue(preview.submitted);
  if (invalidAuth != null) throw InvalidDraft(ordinal, invalidAuth);
  final invalidPacket = packetPreflightIssue(preview.submitted);
  if (invalidPacket != null) throw InvalidDraft(ordinal, invalidPacket);
  final error = await validate(preview.submitted);
  if (error.isNotEmpty) {
    // Never interpolate transport errors, source contents or parser messages.
    final safe = RegExp(
      r'^(yaml|rules|sub-rules|proxy-groups|proxies|listeners|proxy-providers|rule-providers|dns)(\[\d+\])?(\.(type|name|url|payload|behavior|empty-fallback|use|proxies|listen|nameserver|proxy-server-nameserver))?$',
    );
    final binding = RegExp(
      r'^(ss-config|vmess-config|tuic-server\.listen|tunnels\[\d+\]\.(network|address|target))$',
    );
    throw InvalidDraft(
      ordinal,
      error == 'ntp.interval' || binding.hasMatch(error) || safe.hasMatch(error)
          ? error
          : 'core',
    );
  }
}
