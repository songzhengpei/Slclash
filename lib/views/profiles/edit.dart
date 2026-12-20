import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

import 'profile_form.dart';
import 'url_import_decoration.dart';

class EditProfileView extends StatefulWidget {
  final Profile profile;
  final BuildContext context;

  const EditProfileView({
    super.key,
    required this.context,
    required this.profile,
  });

  @override
  State<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<EditProfileView> {
  late final TextEditingController _labelController;
  late final TextEditingController _urlController;
  late final TextEditingController _autoUpdateDurationController;
  late bool _autoUpdate;
  String? _rawText;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final _fileInfoNotifier = ValueNotifier<FileInfo?>(null);
  Uint8List? _fileData;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.profile.label);
    _urlController = TextEditingController(text: widget.profile.url);
    _autoUpdate = widget.profile.autoUpdate;
    _autoUpdateDurationController = TextEditingController(
      text: widget.profile.autoUpdateDuration.inMinutes.toString(),
    );
    _updateFileInfo();
  }

  bool get _dirty => _fileData != null ||
      _urlController.text != widget.profile.url ||
      _labelController.text != widget.profile.label ||
      _autoUpdate != widget.profile.autoUpdate ||
      _autoUpdateDurationController.text != widget.profile.autoUpdateDuration.inMinutes.toString();

  String get _discardText => Localizations.localeOf(context).languageCode == 'zh'
      ? '放弃修改' : 'Discard';

  Future<void> _updateFileInfo() async {
    final file = await widget.profile.file;
    if (!await file.exists()) {
      return;
    }
    final lastModified = await file.lastModified();
    final size = await file.length();
    if (!mounted) {
      return;
    }
    _fileInfoNotifier.value = FileInfo(size: size, lastModified: lastModified);
  }

  Future<void> _handleConfirm() async {
    if (!_formKey.currentState!.validate()) return;
    var profile = widget.profile.copyWith(
      url: _urlController.text,
      label: _labelController.text,
      autoUpdate: _autoUpdate,
      autoUpdateDuration: profileUpdateDuration(
        enabled: _autoUpdate && widget.profile.type == ProfileType.url,
        minutes: _autoUpdateDurationController.text,
        fallback: widget.profile.autoUpdateDuration,
      ),
    );
    final profilesAction = globalState.container.read(
      profilesActionProvider.notifier,
    );
    final hasUpdate = widget.profile.url != profile.url;
    if (_fileData != null) {
      if (profile.type == ProfileType.url && _autoUpdate) {
        final appLocalizations = context.appLocalizations;
        final res = await globalState.showMessage(
          title: appLocalizations.tip,
          message: TextSpan(text: appLocalizations.profileHasUpdate),
        );
        if (res == null || !mounted) return;
        if (res == true) {
          profile = profile.copyWith(autoUpdate: false);
        }
      }
      await profilesAction.replaceProfileSource(profile, _fileData!);
    } else if (!hasUpdate) {
      profilesAction.putProfile(profile);
    } else {
      globalState.safeRun(() async {
        await Future.delayed(commonDuration);
        if (hasUpdate) {
          await profilesAction.updateProfile(profile, publishInput: true);
        }
      });
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _setAutoUpdate(bool value) {
    if (_autoUpdate == value) return;
    setState(() {
      _autoUpdate = value;
    });
  }

  Future<void> _handleSaveEdit(BuildContext context, String data) async {
    final message = await globalState.safeRun<String>(() async {
      final message = await coreController.validateConfigWithData(data);
      return message;
    }, silence: false);
    if (message == null || !context.mounted) return;
    if (message.isNotEmpty) {
      globalState.showMessage(
        title: currentAppLocalizations.tip,
        message: TextSpan(text: message),
      );
      return;
    }
    if (context.mounted) {
      Navigator.of(context).pop(data);
    }
  }

  Future<void> _editProfileFile() async {
    if (_rawText == null) {
      final pending = _fileData;
      final text = await globalState.safeRun<String>(() async {
        if (pending != null) return utf8.decode(pending);
        final path = await appPath.getProfilePath(widget.profile.id.toString());
        return File(path).readAsString();
      });
      if (!mounted || text == null || !identical(pending, _fileData)) return;
      _rawText = text;
    }
    final title = widget.profile.label.takeFirstValid([
      widget.profile.id.toString(),
    ]);
    final editorPage = EditorPage(
      title: title,
      content: _rawText!,
      onSave: (context, _, content) {
        _handleSaveEdit(context, content);
      },
      onPop: (context, _, content) async {
        if (content == _rawText) {
          return true;
        }
        final res = await globalState.showMessage(
          title: title,
          cancelText: _discardText,
          message: TextSpan(text: context.appLocalizations.hasCacheChange),
        );
        if (res == true && context.mounted) {
          await _handleSaveEdit(context, content);
        } else {
          return res == false;
        }
        return false;
      },
    );
    final data = await BaseNavigator.push<String>(context, editorPage);
    if (!mounted || data == null) {
      return;
    }
    _rawText = data;
    _fileData = Uint8List.fromList(utf8.encode(data));
    _fileInfoNotifier.value = _fileInfoNotifier.value?.copyWith(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _uploadProfileFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    if (platformFile?.bytes == null) return;
    _fileData = platformFile?.bytes;
    _rawText = null;
    if (!mounted) {
      return;
    }
    _fileInfoNotifier.value = _fileInfoNotifier.value?.copyWith(
      size: _fileData?.length ?? 0,
      lastModified: DateTime.now(),
    );
  }

  Future<void> _handleBack() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      cancelText: _discardText,
      message: TextSpan(text: appLocalizations.saveChanges),
    );
    if (res == null || !mounted) return;
    if (res == true) {
      await _handleConfirm();
    } else {
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    _fileInfoNotifier.dispose();
    _autoUpdateDurationController.dispose();
    super.dispose();
    globalState.container.read(setupActionProvider.notifier).autoApplyProfile();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final fileActions = ValueListenableBuilder<FileInfo?>(
      valueListenable: _fileInfoNotifier,
      builder: (_, fileInfo, _) {
        return FadeThroughBox(
          alignment: Alignment.centerLeft,
          child: fileInfo == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: useR38 ? 18 : 0),
                  child: _ProfileEditFileActions(
                    description: fileInfo.getDesc(context),
                    onEdit: _editProfileFile,
                    onUpload: _uploadProfileFile,
                  ),
                ),
        );
      },
    );
    return CommonPopScope(
      onPop: (context) {
        if (!_dirty) {
          return true;
        }
        _handleBack();
        return false;
      },
      child: AdaptiveSheetScaffold(
        materialPreview: useR38,
        title: appLocalizations.edit,
        backAction: () {
          if (!_dirty) {
            Navigator.of(context).pop();
            return;
          }
          _handleBack();
        },
        appBarActions: [
          SlAppBarIconAction(
            icon: SurgeIcons.confirm,
            tooltip: appLocalizations.confirm,
            onPressed: _handleConfirm,
          ),
        ],
        body: Form(
          key: _formKey,
          child: useR38
              ? ProfileFormFields(
                  label: _labelController,
                  url: widget.profile.type == ProfileType.url
                      ? _urlController
                      : null,
                  minutes: _autoUpdateDurationController,
                  autoUpdate: _autoUpdate,
                  onUpdateChanged: _setAutoUpdate,
                  fileActions: fileActions,
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    20 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    SurgeField(
                      label: appLocalizations.name,
                      child: TextFormField(
                        textInputAction: TextInputAction.next,
                        controller: _labelController,
                        decoration: surgeInputDecoration(
                          context,
                          hintText: appLocalizations.name,
                        ),
                        validator: (String? value) {
                          if (value == null || value.isEmpty) {
                            return appLocalizations
                                .profileNameNullValidationDesc;
                          }
                          return null;
                        },
                      ),
                    ),
                    if (widget.profile.type == ProfileType.url) ...[
                      const SizedBox(height: 14),
                      SurgeField(
                        label: appLocalizations.url,
                        child: TextFormField(
                          textInputAction: TextInputAction.next,
                          keyboardType: TextInputType.url,
                          controller: _urlController,
                          maxLines: 4,
                          minLines: 1,
                          decoration: surgeInputDecoration(
                            context,
                            hintText: appLocalizations.url,
                          ),
                          validator: (String? value) {
                            if (value == null || value.isEmpty) {
                              return appLocalizations
                                  .profileUrlNullValidationDesc;
                            }
                            if (!value.isUrl) {
                              return appLocalizations
                                  .profileUrlInvalidValidationDesc;
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                      SurgeToggleFieldRow(
                        label: appLocalizations.autoUpdate,
                        value: _autoUpdate,
                        onChanged: _setAutoUpdate,
                      ),
                      SurgeAnimatedReveal(
                        visible: _autoUpdate,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: SurgeField(
                            label: appLocalizations.autoUpdateInterval,
                            child: TextFormField(
                              textInputAction: TextInputAction.next,
                              keyboardType: TextInputType.number,
                              controller: _autoUpdateDurationController,
                              decoration: surgeInputDecoration(
                                context,
                                hintText: appLocalizations.autoUpdateInterval,
                              ),
                              validator: (String? value) {
                                if (!_autoUpdate) return null;
                                if (value == null || value.isEmpty) {
                                  return appLocalizations
                                      .profileAutoUpdateIntervalNullValidationDesc;
                                }
                                try {
                                  int.parse(value);
                                } catch (_) {
                                  return appLocalizations
                                      .profileAutoUpdateIntervalInvalidValidationDesc;
                                }
                                return null;
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    fileActions,
                  ],
                ),
        ),
      ),
    );
  }
}

class _ProfileEditFileActions extends StatelessWidget {
  const _ProfileEditFileActions({
    required this.description,
    required this.onEdit,
    required this.onUpload,
  });

  final String description;
  final VoidCallback onEdit;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final appLocalizations = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
          child: Text(
            description,
            maxLines: useR38 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style:
                (useR38
                        ? context.typography.supporting
                        : context.typography.badgeLabel)
                    .copyWith(color: surge.textSecondary),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _ProfileEditActionButton(
                icon: SurgeIcons.edit,
                label: appLocalizations.edit,
                onPressed: onEdit,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ProfileEditActionButton(
                icon: SurgeIcons.upload,
                label: appLocalizations.upload,
                onPressed: onUpload,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ProfileEditActionButton extends StatelessWidget {
  const _ProfileEditActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    if (useR38) {
      final input = urlImportDecoration(context);
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: SlIcon(icon, size: 16),
        label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          foregroundColor: surge.textPrimary,
          backgroundColor: input.fillColor,
          side: input.enabledBorder?.borderSide,
          textStyle: context.typography.controlLabel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(surge.radii.smallCard),
          ),
        ),
      );
    }
    return SizedBox(
      height: 40,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: SlIcon(icon, size: 18),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: surge.fill,
          foregroundColor: surge.textPrimary,
          textStyle: context.typography.controlLabel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(surge.radii.smallCard),
          ),
        ),
      ),
    );
  }
}
