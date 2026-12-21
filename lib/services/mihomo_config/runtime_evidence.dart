import 'dart:convert';

import 'runtime_document.dart';
import 'runtime_draft.dart';
import 'runtime_edits.dart';
import 'structural_config_diff.dart';

// Go sorts UTF-8 keys by bytes. Dart's default UTF-16 comparison puts
// supplementary characters before some BMP keys, so compare scalar values.
int _providerOrder(String a, String b) {
  final left = a.runes.iterator;
  final right = b.runes.iterator;
  while (left.moveNext()) {
    if (!right.moveNext()) return 1;
    final delta = left.current - right.current;
    if (delta != 0) return delta;
  }
  return right.moveNext() ? -1 : 0;
}

class ProviderSizes {
  const ProviderSizes._(this.proxies, this.rules);
  static const unknown = ProviderSizes._({}, {});
  final Map<String, int> proxies, rules;

  static Map<String, int> _decode(dynamic declared, dynamic sizes) {
    if (declared is! Map ||
        declared.isEmpty ||
        declared.length > 512 ||
        sizes is! List ||
        sizes.length != declared.length ||
        sizes.any((n) => n is! int || n < 0 || n > 0x7fffffff) ||
        declared.keys.any((name) => name is! String || name.isEmpty)) {
      return const {};
    }
    final sorted = declared.keys.cast<String>().toList()..sort(_providerOrder);
    return Map.unmodifiable({
      for (final (i, key) in sorted.indexed) key: sizes[i] as int,
    });
  }

  int? forPath(List<String> path) {
    if (path.length != 2) return null;
    return switch (path.first) {
      'proxy-providers' => proxies[path.last],
      'rule-providers' => rules[path.last],
      _ => null,
    };
  }
}

enum RuntimeEvidence { expected, parsed, live }

/// A path can be explicitly null. False, zero and an empty string are values.
bool containsPath(dynamic value, Iterable<String> path) {
  for (final part in path) {
    if (value is Map && value.containsKey(part)) {
      value = value[part];
    } else if (value is List) {
      final index = int.tryParse(part);
      if (index == null || index < 0 || index >= value.length) return false;
      value = value[index];
    } else {
      return false;
    }
  }
  return true;
}

const dnsIpv6Path = ['dns', 'ipv6'];

class DnsIpv6Outcome {
  const DnsIpv6Outcome(this.requested, this.expected, this.core);
  final bool? requested;
  final bool? expected;
  final bool? core;
  bool get constrained =>
      requested == true && expected == false && core == false;

  factory DnsIpv6Outcome.from(Document intent, Document result) {
    bool? flag(dynamic v) => v is bool ? v : null;
    return DnsIpv6Outcome(
      flag(valueAt(intent, dnsIpv6Path)),
      flag(valueAt(result, dnsIpv6Path)),
      flag(result['ipv6']),
    );
  }
}

class RuntimeFieldReading {
  const RuntimeFieldReading(this.value, this.evidence);
  final dynamic value;
  final RuntimeEvidence evidence;
}

/// Compute once per edit, never per row. Applying local edits a second time
/// to a global draft would lose the distinction between scope and result.
class RuntimeProjection {
  RuntimeProjection(this.draft, {RuntimeDocument? confirmed}) {
    submitted = confirmed?.submitted;
    previous =
        confirmed != null &&
        (confirmed.input.version != draft.document.input.version ||
            !deepConfigEquals(confirmed.submitted, draft.document.submitted));
    final document = draft.document;
    saved = document.submitted;
    intent = document.intent(document.input.store);
    if (draft.dirty) {
      try {
        final store = draft.proposed;
        proposedIntent = document.intent(store);
        proposed = document.resolve(store);
      } on Object {
        // A half-typed port or a temporarily invalid structure has no preview.
        // Keep the saved projection intact so the draft remains repairable.
        proposed = null;
      }
    } else {
      proposedIntent = intent;
      proposed = saved;
    }
  }

  final RuntimeDraft draft;
  late final Document? submitted;
  late final Set<String> pinned = draft.pinned;
  late final bool previous;
  late final Document withGlobal = draft.document.forScope(
    draft.document.input.scope,
    draft.store,
  );
  late final Document saved;
  late final Document intent;
  Document? proposed;
  Document? proposedIntent;

  Document? _sample;
  ProviderSizes _sizes = ProviderSizes.unknown;

  // Never attach the prior document's ordinals to a draft. The service has
  // already checked the committed digest. Cache only for this exact sample.
  ProviderSizes providerSizes(Document readback) {
    if (draft.global ||
        previous ||
        !identical(proposed, saved) ||
        readback.isEmpty) {
      return ProviderSizes.unknown;
    }
    if (!identical(_sample, readback)) {
      _sample = readback;
      _sizes = ProviderSizes._(
        ProviderSizes._decode(
          saved['proxy-providers'],
          readback['proxyProviderSizes'],
        ),
        ProviderSizes._decode(
          saved['rule-providers'],
          readback['ruleProviderSizes'],
        ),
      );
    }
    return _sizes;
  }

  DnsIpv6Outcome get dns => DnsIpv6Outcome.from(intent, saved);
  DnsIpv6Outcome? get nextDns => proposed == null || proposedIntent == null
      ? null
      : DnsIpv6Outcome.from(proposedIntent!, proposed!);

  RuntimeFieldReading field(List<String> path, Document readback) {
    final expected = valueAt(saved, path);
    for (final evidence in [RuntimeEvidence.live, RuntimeEvidence.parsed]) {
      final observed = valueAt(readback[evidence.name], path);
      if (observed is bool || observed is num || observed is String) {
        return RuntimeFieldReading(observed, evidence);
      }
    }
    return RuntimeFieldReading(expected, RuntimeEvidence.expected);
  }

  /// Compare a sample only against the document acknowledged for that
  /// session. Without a record, callers may supply a synthetic paired sample
  /// in tests. The production reader withholds unpaired samples.
  Document get baseline => submitted ?? saved;

  RuntimeComparison compare(List<String> path, Document readback) {
    final key = jsonEncode(path);
    final reasons = <RuntimeDifference>{};
    final source = draft.document.input.parts?.source;
    final submittedValue = valueAt(baseline, path);
    final reading = field(path, readback);
    final matches = valueAt(readback['matchesParsed'], path);
    final count = valueAt(readback['parsedCounts'], path);
    final configured = submittedValue is Map || submittedValue is List
        ? submittedValue.length as int
        : null;
    if (draft.document.conflicts.contains(key)) {
      reasons.add(RuntimeDifference.conflict);
    }
    if (matches == false) reasons.add(RuntimeDifference.parsedMismatch);
    if (matches == true && !containsPath(baseline, path)) {
      reasons.add(RuntimeDifference.noBaseline);
    }
    if (reading.evidence != RuntimeEvidence.expected) {
      final observed = reading.value;
      if (!_comparable(submittedValue, observed)) {
        reasons.add(RuntimeDifference.noBaseline);
      } else if (!equivalentValue(path, submittedValue, observed)) {
        reasons.add(
          reading.evidence == RuntimeEvidence.live
              ? RuntimeDifference.live
              : RuntimeDifference.parsed,
        );
      }
    } else if (count is int && count >= 0) {
      reasons.add(
        configured == null
            ? RuntimeDifference.noBaseline
            : configured != count
            ? RuntimeDifference.count
            : RuntimeDifference.countOnly,
      );
    } else if (matches is! bool) {
      reasons.add(RuntimeDifference.unverified);
    }
    if (previous && _different(baseline, saved, path)) {
      reasons.add(RuntimeDifference.version);
    }
    if (changed(path) ||
        _different(draft.initial, draft.values, path) ||
        pinned.contains(key) ||
        draft.resetKeys.contains(key) ||
        draft.resetAll && draft.existing.containsKey(key)) {
      reasons.add(RuntimeDifference.draft);
    }
    if (containsPath(source, path) && _different(source!, saved, path) ||
        _different(draft.document.inherited, intent, path) ||
        _different(intent, saved, path)) {
      reasons.add(RuntimeDifference.configuration);
    }
    return RuntimeComparison(
      reasons,
      configured,
      count is int && count >= 0 ? count : null,
    );
  }

  bool changed(List<String> path) =>
      proposed != null &&
      (containsPath(proposed, path) != containsPath(saved, path) ||
          !deepConfigEquals(valueAt(saved, path), valueAt(proposed, path)));
}

enum RuntimeDifference {
  conflict,
  live,
  parsedMismatch,
  parsed,
  count,
  noBaseline,
  version,
  draft,
  configuration,
  countOnly,
  unverified,
}

class RuntimeComparison {
  const RuntimeComparison(this.reasons, this.configuredCount, this.parsedCount);
  final Set<RuntimeDifference> reasons;
  final int? configuredCount;
  final int? parsedCount;

  RuntimeDifference? get main {
    for (final reason in RuntimeDifference.values) {
      if (reasons.contains(reason)) return reason;
    }
    return null;
  }
}

bool _comparable(dynamic a, dynamic b) =>
    a is num && b is num ||
    a is String && b is String ||
    a is bool && b is bool;

bool _different(Document a, Document b, List<String> path) =>
    containsPath(a, path) != containsPath(b, path) ||
    !equivalentValue(path, valueAt(a, path), valueAt(b, path));

/// Compare only known enum and set fields semantically. Go reports fixed
/// durations in the same scalar units as YAML. Avoid parsing free-form
/// strings or sorting ordered rules, group members or DNS fallbacks.
bool equivalentValue(List<String> path, dynamic a, dynamic b) {
  if (deepConfigEquals(a, b)) return true;
  final name = path.join('/');
  if (a is String &&
      b is String &&
      const {
        'mode',
        'log-level',
        'find-process-mode',
        'geodata-loader',
        'geosite-matcher',
        'tun/stack',
        'dns/enhanced-mode',
        'dns/cache-algorithm',
      }.contains(name)) {
    return a.toLowerCase() == b.toLowerCase();
  }
  if (a is List && b is List) {
    if (const {
      'lan-allowed-ips',
      'lan-disallowed-ips',
      'skip-auth-prefixes',
      'tun/include-uid',
      'tun/exclude-uid',
      'tun/include-package',
      'tun/exclude-package',
    }.contains(name)) {
      final left = a.toSet(), right = b.toSet();
      return left.length == right.length && left.containsAll(right);
    }
    if (const {'proxies', 'proxy-groups', 'listeners'}.contains(name)) {
      Map<String, dynamic>? index(List rows) {
        final named = <String, dynamic>{};
        for (final row in rows) {
          if (row is! Map ||
              row['name'] is! String ||
              named.containsKey(row['name'])) {
            return null;
          }
          named[row['name'] as String] = row;
        }
        return named;
      }

      final left = index(a);
      return left != null && deepConfigEquals(left, index(b));
    }
  }
  return false;
}
