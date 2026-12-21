import 'package:fl_clash/providers/basic_preview.dart';
import 'package:fl_clash/services/mihomo_config/runtime_document.dart';
import 'package:fl_clash/services/mihomo_config/runtime_draft.dart';
import 'package:fl_clash/services/mihomo_config/runtime_edits.dart';
import 'package:fl_clash/services/mihomo_config/runtime_evidence.dart';
import 'package:fl_clash/services/mihomo_config/runtime_origin.dart';
import 'package:fl_clash/services/settings/vpn_receipt.dart';

import 'basic_review.dart';
import 'dns_review.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'dns_outcome.dart';

const bool useR42 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R42');

// Scope the readiness check to this visit and profile. In particular, don't
// restart the check when connecting changes coreStatusProvider.
final _dnsReadyProvider = FutureProvider.autoDispose<bool>((ref) async {
  final profile = ref.watch(currentProfileProvider);
  if (profile == null) return false;
  final ensureReady = ref.read(coreActionProvider.notifier).ensureCoreReady;
  for (var attempt = 0; attempt < 2; attempt++) {
    // Starting the core can synchronously update providers. Defer past build.
    await Future<void>.delayed(Duration(milliseconds: attempt == 0 ? 0 : 400));
    if (!ref.mounted) return false;
    try {
      if (await ensureReady().timeout(const Duration(seconds: 12))) {
        if (!ref.mounted) return false;
        // An earlier lookup may have cached null before initialization.
        ref.invalidate(basicPreviewProvider);
        ref.invalidate(dnsInspectionProvider);
        ref.invalidate(dnsSettingsSourceProvider);
        return true;
      }
    } catch (_) {
      // Fall through to the bounded retry or the manual retry action.
    }
  }
  return false;
});

final dnsPanelSourceProvider =
    Provider.autoDispose<AsyncValue<DnsSettingsSource?>>((ref) {
      final ready = ref.watch(_dnsReadyProvider);
      if (ready.isLoading) return const AsyncLoading();
      if (ready.asData?.value != true) return const AsyncData(null);
      final source = ref.watch(dnsSettingsSourceProvider);
      // A refresh may retain the previous value. Never expose that profile's gate.
      if (source.hasError) return const AsyncData(null);
      if (source.isLoading) return const AsyncLoading();
      return source;
    });

extension DnsPanelAccess on AsyncValue<DnsSettingsSource?> {
  bool get editable =>
      !isLoading &&
      !hasError &&
      (asData?.value == DnsSettingsSource.override ||
          asData?.value == DnsSettingsSource.automatic);
}

class DnsSourcePanel extends ConsumerWidget {
  const DnsSourcePanel({super.key, required this.presetsBuilder});

  final Widget Function(bool editable) presetsBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final hasProfile = ref.watch(currentProfileProvider) != null;
    final scope = ref.watch(activeScopeProvider);
    final state = ref.watch(dnsPanelSourceProvider);
    final source = state.asData?.value;
    final doc = source == null ? null : ref.watch(basicDocumentProvider);
    final observation = source == null
        ? null
        : ref.watch(dnsInspectionProvider);
    final details = observation != null && !observation.isLoading
        ? observation.asData?.value
        : null;
    final override = ref.watch(scopedOverrideDnsProvider);
    final retry = hasProfile && source == null && !state.isLoading;
    final (title, description) = switch (source) {
      DnsSettingsSource.subscription => (
        zh ? '来自订阅' : 'From subscription',
        zh
            ? '下方的应用预设仅供查看，开启后才会使用。'
            : 'App presets are read-only until enabled.',
      ),
      DnsSettingsSource.override => (
        zh ? '使用应用设置' : 'Using app settings',
        zh
            ? '应用预设已替代订阅中的 DNS 设置。'
            : 'App presets replace the subscription’s DNS settings.',
      ),
      DnsSettingsSource.automatic => (
        zh ? '应用已自动补全' : 'Added by the app',
        zh
            ? '订阅未启用 DNS，应用预设补入系统 DNS。'
            : 'Subscription DNS is off. App presets include system DNS.',
      ),
      null when !hasProfile => (
        zh ? '未选择订阅' : 'No subscription selected',
        zh
            ? '添加或选择订阅后即可确认 DNS 来源。'
            : 'Add or select a subscription to check its DNS source.',
      ),
      null when state.isLoading => (
        zh ? '正在确认来源' : 'Checking DNS source',
        zh
            ? '正在读取当前订阅的 DNS 设置。'
            : 'Reading DNS settings for the selected subscription.',
      ),
      null => (
        zh ? '暂时无法确认' : 'Source unavailable',
        zh
            ? '未能读取当前订阅的 DNS 设置。'
            : 'Could not read DNS settings for the selected subscription.',
      ),
    };
    void toggle() {
      if (scope == null || ref.read(activeScopeProvider) != scope) return;
      reviewDnsToggle(ref, doc, !override);
    }

    return SingleChildScrollView(
      padding: EdgeInsets.only(
        top: 8,
        bottom: 32 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurgeCard(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CustomPaint(
                        size: const Size.square(24),
                        painter: _DnsGlyph(
                          surge.textPrimary.withValues(alpha: 0.88),
                          Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xff5ed9bd)
                              : const Color(0xff198d79),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                title,
                                style: type.cardTitle.copyWith(
                                  color: surge.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              description,
                              style: type.supporting.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                            if (details != null && details.source == source)
                              _DnsOutcomeLine(details, doc),
                            if (retry)
                              TextButton.icon(
                                onPressed: () =>
                                    ref.invalidate(_dnsReadyProvider),
                                icon: const SlIcon(SurgeIcons.replay, size: 17),
                                label: Text(zh ? '重试' : 'Retry'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (scope != null && source != null)
                  Divider(
                    height: 0,
                    thickness: surge.spacing.hairline,
                    indent: 52,
                    endIndent: 16,
                    color: surge.separator,
                  ),
                if (scope != null && source != null)
                  Semantics(
                    toggled: override,
                    child: SurgePressable(
                      scaleFeedback: false,
                      onTap: toggle,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(52, 12, 16, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                zh ? '使用应用的 DNS 设置' : 'Use app DNS settings',
                                style: type.rowTitle.copyWith(
                                  color: surge.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            ExcludeSemantics(
                              child: IgnorePointer(
                                child: SurgeSwitch(
                                  value: override,
                                  glass: true,
                                  onChanged: (_) => toggle(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (source != null)
            KeyedSubtree(
              key: ValueKey((scope, source)),
              child: presetsBuilder(scope != null && state.editable),
            ),
        ],
      ),
    );
  }
}

class _DnsGlyph extends CustomPainter {
  const _DnsGlyph(this.ink, this.accent);
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (final top in [3.75, 13.25]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(2.5, top, 19, 7),
          const Radius.circular(2.8),
        ),
        pen,
      );
      canvas.drawLine(Offset(6.5, top + 3.5), Offset(10.5, top + 3.5), pen);
    }
    pen
      ..color = accent
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(17.25, 7.25), 1.25, pen);
    canvas.drawCircle(const Offset(17.25, 16.75), 1.25, pen);
  }

  @override
  bool shouldRepaint(_DnsGlyph oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.accent != accent;
}
