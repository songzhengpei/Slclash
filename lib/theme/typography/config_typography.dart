import 'package:fl_clash/widgets/surge/surge_theme_extension.dart';
import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';

import 'surge_typography.dart';

const double minYamlZoom = 0.75;
const double maxYamlZoom = 1.65;

double clampYamlZoom(double scale) => scale.clamp(minYamlZoom, maxYamlZoom);

extension ConfigTypography on SurgeTypography {
  TextStyle get configCode => technical.copyWith(fontFamily: 'monospace');

  TextStyle configCodeScaled(double scale) {
    final factor = clampYamlZoom(scale);
    if (factor == 1.0) return configCode;
    return configCode.copyWith(
      fontSize: (configCode.fontSize ?? 12.5) * factor,
    );
  }

  TextStyle get yamlBlock => configCode.copyWith(height: 1.55);

  TextStyle yamlBlockScaled(double scale) {
    final factor = clampYamlZoom(scale);
    if (factor == 1.0) return yamlBlock;
    return yamlBlock.copyWith(
      fontSize: (yamlBlock.fontSize ?? 12.5) * factor,
    );
  }

  TextStyle get diffMarker => yamlBlock.copyWith(fontWeight: FontWeight.bold);

  TextStyle diffMarkerScaled(double scale) {
    final factor = clampYamlZoom(scale);
    if (factor == 1.0) return diffMarker;
    return diffMarker.copyWith(
      fontSize: (diffMarker.fontSize ?? 12.5) * factor,
    );
  }

  CodeEditorStyle yamlEditorStyle(
    SurgeTheme surge,
    CodeHighlightTheme theme, {
    double scale = 1.0,
  }) {
    final mono = configCodeScaled(scale);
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
