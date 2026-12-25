part of '../action.dart';

class _UpdateDownloadProgressDialog extends StatelessWidget {
  const _UpdateDownloadProgressDialog({required this.progress});

  final ValueNotifier<double?> progress;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: currentAppLocalizations.downloadUpdate,
      overrideScroll: true,
      child: ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (_, value, _) {
          final percent = value == null ? null : (value * 100).floor();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 64,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: surge.fill,
                  borderRadius: BorderRadius.circular(surge.radii.card),
                  border: Border.all(color: surge.separator, width: 0.5),
                ),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 36,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: value,
                            strokeWidth: 3,
                            color: surge.primary,
                            backgroundColor: surge.separator,
                          ),
                          SlIcon(
                            SurgeIcons.download,
                            size: 18,
                            color: surge.primary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        percent == null
                            ? currentAppLocalizations.downloadingApk
                            : currentAppLocalizations.downloadingApkProgress(
                                percent,
                              ),
                        maxLines: 2,
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: value,
                  color: surge.primary,
                  backgroundColor: surge.fill,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                currentAppLocalizations.apkInstallAfterDownload,
                style: context.typography.supporting.copyWith(
                  color: surge.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  SurgeDialogActionButton(
                    label: currentAppLocalizations.cancel,
                    onPressed: value == 1
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _UpdateAvailableDialog extends StatefulWidget {
  const _UpdateAvailableDialog({
    required this.choices,
    required this.cancelText,
  });

  final List<UpdateCheck> choices;
  final String cancelText;

  @override
  State<_UpdateAvailableDialog> createState() => _UpdateAvailableDialogState();
}

class _UpdateAvailableDialogState extends State<_UpdateAvailableDialog> {
  int selected = 0;

  @override
  Widget build(BuildContext context) {
    final choice = widget.choices[selected];
    final tagName = choice.tag;
    final submits = utils.parseReleaseBody(choice.body);
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: currentAppLocalizations.discoverNewVersion,
      overrideScroll: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: surge.fill,
              borderRadius: BorderRadius.circular(surge.radii.card),
              border: Border.all(color: surge.separator, width: 0.5),
            ),
            child: Row(
              children: [
                SlIcon(SurgeIcons.newRelease, color: surge.primary, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tagName.takeFirstValid([
                      currentAppLocalizations.newVersion,
                    ]),
                    maxLines: 2,
                    style: context.typography.cardTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.choices.length > 1) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                SurgeDialogActionButton(
                  label:
                      '${settingsText(context, '改选', 'Switch to')} ${widget.choices[1 - selected].tag}',
                  onPressed: () => setState(() => selected = 1 - selected),
                ),
              ],
            ),
          ],
          if (submits.isNotEmpty) ...[
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: Scrollbar(
                thumbVisibility: false,
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: submits.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, index) =>
                      _UpdateChangeItem(text: submits[index]),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SurgeDialogActionRow(
            cancelLabel: widget.cancelText,
            submitLabel: currentAppLocalizations.download,
            onCancel: () => Navigator.of(context).pop(-1),
            onSubmit: () => Navigator.of(context).pop(selected),
          ),
        ],
      ),
    );
  }
}

class _UpdateStatusDialog extends StatelessWidget {
  const _UpdateStatusDialog({
    required this.title,
    required this.message,
    required this.icon,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      title: title,
      overrideScroll: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: surge.fill,
              borderRadius: BorderRadius.circular(surge.radii.card),
              border: Border.all(color: surge.separator, width: 0.5),
            ),
            child: Row(
              children: [
                SlIcon(icon, color: surge.primary, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: context.typography.body.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              SurgeDialogActionButton(
                label: currentAppLocalizations.confirm,
                onPressed: () => Navigator.of(context).pop(),
                primary: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UpdateChangeItem extends StatelessWidget {
  const _UpdateChangeItem({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: surge.primary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: context.typography.supporting.copyWith(
              color: surge.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
