import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
        zh ? '订阅 DNS' : 'Subscription DNS',
        zh ? '开启覆写后将使用应用预设。' : 'Enable override to use app presets.',
      ),
      DnsSettingsSource.override => (
        zh ? '应用覆写' : 'App override',
        zh
            ? '应用预设已替代订阅中的 DNS。'
            : 'App presets replace the subscription’s DNS settings.',
      ),
      DnsSettingsSource.automatic => (
        zh ? '自动补全' : 'Automatic fallback',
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
      ref.read(overrideDnsProvider.notifier).setForProfile(!override);
    }
    return ListView(
      padding: EdgeInsets.only(
        top: 8,
        bottom: 32 + MediaQuery.paddingOf(context).bottom,
      ),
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
                            _DnsOutcomeLine(details),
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
              if (scope != null) Divider(
                height: 0,
                thickness: surge.spacing.hairline,
                indent: 52,
                endIndent: 16,
                color: surge.separator,
              ),
              if (scope != null) Semantics(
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
                            zh ? '覆写订阅 DNS' : 'Override subscription DNS',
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
        if (source != null) KeyedSubtree(
          key: ValueKey((scope,source)),
          child: presetsBuilder(scope != null && state.editable),
        ),
      ],
    );
  }
}

class _DnsOutcomeLine extends StatelessWidget {
  const _DnsOutcomeLine(this.details);
  final DnsInspection details;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final state = details.ipv6;
    String label(bool? v) => v == null
        ? '—'
        : v
        ? (zh ? '开启' : 'On')
        : (zh ? '关闭' : 'Off');
    final message = [
      if (details.parsed != null)
        zh
            ? 'DNS IPv6 · 内核解析 ${label(details.parsed)}'
            : 'DNS IPv6 · Parsed ${label(details.parsed)}',
      if (details.parsed == null || details.parsed != state.expected)
        zh
            ? 'DNS IPv6 · 预计提交 ${label(state.expected)}'
            : 'DNS IPv6 · Expected ${label(state.expected)}',
      if (state.constrained)
        zh
            ? '已保存设置为开启，受内核 IPv6 限制，预计提交为关闭。'
            : 'Requested on. Core IPv6 limits DNS IPv6 to off.',
      if (details.script) zh ? '沿用上次脚本结果' : 'Using last script result',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        message.join('\n'),
        style: context.typography.supporting.copyWith(
          color: SurgeTheme.of(context).textPrimary,
        ),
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
