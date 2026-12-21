import 'package:fl_clash/widgets/surge/surge_feedback.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/common/color.dart';
import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/theme/typography/typography_context.dart';
import 'package:fl_clash/theme/typography/type_scale.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/widgets/editor_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class InitErrorScreen extends StatefulWidget {
  final Object error;
  final StackTrace stack;

  final bool renewal;
  const InitErrorScreen({
    super.key,
    required this.error,
    required this.stack,
    this.renewal = useR48,
  });

  @override
  State<InitErrorScreen> createState() => _InitErrorScreenState();
}

class _InitErrorScreenState extends State<InitErrorScreen> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _copying = false;

  // Exception messages may contain the entire input, including credentials.
  // Keep only the type and Dart frame symbols, both on screen and on copy.
  String get _errorType {
    final error = widget.error;
    if (error is! String) return error.runtimeType.toString();
    return RegExp(
          r'^[a-zA-Z_][a-zA-Z0-9_]*(?:Exception|Error)(?=:|$)',
        ).firstMatch(error)?.group(0) ??
        'Error';
  }

  String get _frames {
    final symbol = RegExp(r'^#\d+\s+[\w$.<>]+(?=\s+\(|$)', multiLine: true);
    final frames = symbol
        .allMatches(widget.stack.toString())
        .take(30)
        .map((match) => match.group(0)!)
        .join('\n');
    return frames.isEmpty ? '—' : frames;
  }

  @override
  Widget build(BuildContext context) =>
      ScaffoldMessenger(key: _messenger, child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.renewal) {
      final l = AppLocalizations.maybeOf(context);
      final dark = Theme.of(context).brightness == Brightness.dark;
      final ink = dark ? Colors.white : Colors.black87;
      final muted = dark ? Colors.white70 : Colors.black54;
      Widget details(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: SlclashTypeScale.sectionTitle.copyWith(color: muted),
          ),
          const SizedBox(height: 8),
          SelectableText(
            value,
            style: SlclashTypeScale.technical.copyWith(color: ink),
          ),
        ],
      );
      return Scaffold(
        backgroundColor: dark
            ? const Color(0xff161616)
            : const Color(0xfff8f8f7),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
            children: [
              Row(
                children: [
                  SlIcon(
                    SurgeIcons.errorOutline,
                    color: colorScheme.error,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l?.initFailed ?? 'Initialization failed',
                      style: SlclashTypeScale.rootAppBarTitle.copyWith(
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                l?.initFailedDescription ?? 'The app could not start.',
                style: SlclashTypeScale.body.copyWith(color: muted),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: dark ? const Color(0xff232323) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: ink.withValues(alpha: .12),
                    width: .5,
                  ),
                ),
                child: Column(
                  children: [
                    details(l?.errorDetails ?? 'Error details', _errorType),
                    Divider(height: 32, color: ink.withValues(alpha: .12)),
                    details(l?.stackTrace ?? 'Stack trace', _frames),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: dark ? Colors.black : Colors.white,
              minimumSize: const Size(0, 48),
            ),
            onPressed: _copyToClipboard,
            icon: const SlIcon(SurgeIcons.copy, size: 18),
            label: Text(l?.copyDetails ?? 'Copy details'),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(context.appLocalizations.initFailed),
        backgroundColor: colorScheme.error,
        foregroundColor: colorScheme.onError,
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SlIcon(
                    SurgeIcons.warning,
                    color: colorScheme.error,
                    size: 32,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.appLocalizations.initFailedDescription,
                      style: context.typography.cardTitle,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _buildSectionLabel(
                context,
                context.appLocalizations.errorDetails,
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer.opacity50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colorScheme.error.opacity50),
                ),
                child: SelectableText(
                  _errorType,
                  style: context.typography.technical.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _buildSectionLabel(context, context.appLocalizations.stackTrace),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.grey[900]
                      : Colors.grey[200],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.opacity50),
                ),
                child: SelectableText(
                  _frames,
                  style: context.typography.technical,
                ),
              ),
              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _copyToClipboard,
        label: Text(context.appLocalizations.copyDetails),
        icon: const SlIcon(SurgeIcons.copy),
        backgroundColor: colorScheme.error,
        foregroundColor: colorScheme.onError,
      ),
    );
  }

  Widget _buildSectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text(text, style: context.typography.sectionTitle),
    );
  }

  Future<void> _copyToClipboard() async {
    if (_copying) return;
    _copying = true;
    var copied = false;
    try {
      final text =
          '=== ERROR ===\n$_errorType\n\n=== STACK TRACE ===\n$_frames';
      await Clipboard.setData(ClipboardData(text: text));
      copied = true;
    } catch (_) {
      // Do not disclose the clipboard payload or the platform exception.
    } finally {
      _copying = false;
    }
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    showPageFeedback(
      context,
      _messenger.currentState!,
      renewal: widget.renewal,
      tone: copied ? SurgeFeedbackTone.success : SurgeFeedbackTone.error,
      message: copied
          ? AppLocalizations.maybeOf(context)?.errorDetailsCopied ??
                'Error details copied'
          : zh
          ? '复制失败，请重试'
          : 'Could not copy details. Try again.',
    );
  }
}
