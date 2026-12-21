import 'runtime_draft.dart';
import 'runtime_edits.dart';
import 'structural_config_diff.dart';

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
  RuntimeProjection(RuntimeDraft draft) {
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

  late final Document saved;
  late final Document intent;
  Document? proposed;
  Document? proposedIntent;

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

  bool changed(List<String> path) =>
      proposed != null &&
      (containsPath(proposed, path) != containsPath(saved, path) ||
          !deepConfigEquals(valueAt(saved, path), valueAt(proposed, path)));
}
