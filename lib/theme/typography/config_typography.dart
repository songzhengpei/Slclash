import 'package:fl_clash/widgets/surge/surge_theme_extension.dart';
import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';

import 'surge_typography.dart';

extension ConfigTypography on SurgeTypography {
  TextStyle get configCode => technical.copyWith(fontFamily: 'monospace');

  TextStyle get yamlBlock => configCode.copyWith(height: 1.55);

  TextStyle get diffMarker => yamlBlock.copyWith(fontWeight: FontWeight.bold);

  CodeEditorStyle yamlEditorStyle(SurgeTheme surge, CodeHighlightTheme theme) {
    final mono = configCode;
    return CodeEditorStyle(
      fontFamily: mono.fontFamily,
      fontFamilyFallback: [
        if (rowTitle.fontFamily case final String family) family,
        'sans-serif',
      ],
      fontSize: mono.fontSize,
      textColor: surge.textPrimary,
      backgroundColor: surge.card,
      hintTextColor: surge.textSecondary,
      highlightColor: surge.primary.withValues(alpha: .18),
      codeTheme: theme,
    );
  }
}
