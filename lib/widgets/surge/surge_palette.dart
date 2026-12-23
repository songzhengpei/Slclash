part of 'surge_tokens.dart';

/// Named state, traffic, and dashboard colors which previously lived in page
/// constants.  Keeping the original values makes this a rendering-equivalent
/// refactor for fixed and dynamic themes.
@immutable
class SurgeStateColors {
  const SurgeStateColors({
    required this.toggleActive,
    required this.onToggleActive,
    required this.heroStart,
    required this.heroPause,
    required this.heroStop,
    required this.onHeroAction,
    required this.heroLink,
  });

  final Color toggleActive;
  final Color onToggleActive;
  final Color heroStart;
  final Color heroPause;
  final Color heroStop;
  final Color onHeroAction;

  /// Accent for the dashboard hero's confirmed link state (icon, light path
  /// and status word). Kept as a fixed semantic color per theme rather than
  /// derived from `primary`, so a warm-grey primary never reads as "connected".
  final Color heroLink;

  /// The active-profile status intentionally shares the mainline start green.
  Color get profileActive => heroStart;

  static SurgeStateColors lerp(
    SurgeStateColors a,
    SurgeStateColors b,
    double t,
  ) {
    return SurgeStateColors(
      toggleActive: Color.lerp(a.toggleActive, b.toggleActive, t)!,
      onToggleActive: Color.lerp(a.onToggleActive, b.onToggleActive, t)!,
      heroStart: Color.lerp(a.heroStart, b.heroStart, t)!,
      heroPause: Color.lerp(a.heroPause, b.heroPause, t)!,
      heroStop: Color.lerp(a.heroStop, b.heroStop, t)!,
      onHeroAction: Color.lerp(a.onHeroAction, b.onHeroAction, t)!,
      heroLink: Color.lerp(a.heroLink, b.heroLink, t)!,
    );
  }
}

/// Card and row ink, independent of the older [SurgeStateColors] controls.
/// Use onAction on start and stop, and onResume on the amber button.
@immutable
class SurgePalette {
  const SurgePalette._({
    required this.start,
    required this.stop,
    required this.connected,
    required this.idle,
    required this.paused,
    required this.pausedFill,
    required this.pausedMark,
    required this.pausedTitle,
    required this.url,
    required this.file,
    required this.check,
    required this.idleGlow,
    required this.connectedGlow,
    required this.latencyGood,
    required this.latencySlow,
    required this.latencyFailed,
    required this.selector,
    required this.urlTest,
    required this.fallback,
    required this.loadBalance,
    required this.relay,
  });

  final Color start, stop;
  Color get onAction => Colors.white;
  Color get resume => const Color(0xFFFFC15C);
  Color get onResume => const Color(0xFF502B03);
  Color get pausedGlow => const Color(0xFFE99C32);
  final Color pausedFill, pausedMark, pausedTitle;
  final Color connected, idle, paused;
  final Color url, file, check;
  final Color idleGlow, connectedGlow;
  final Color latencyGood, latencySlow, latencyFailed;
  final Color selector, urlTest, fallback, loadBalance, relay;

  factory SurgePalette.fromColors(SurgeColors colors) {
    final dark = colors.brightness == Brightness.dark;
    final gray = colors.family == SurgeColorFamily.grayBlack;
    final dynamicColor = colors.family == SurgeColorFamily.dynamicColor;
    final primary = colors.primary;
    final accent = surgeSelectionAccent(
      colors.textPrimary,
      primary,
      colors.brightness,
    );
    // On dynamic themes, shift a functional hue by at most 15 degrees.
    Color harmonize(Color color) => dynamicColor
        ? Color(Blend.harmonize(color.toARGB32(), primary.toARGB32()))
        : color;

    // Calibrate text for the least favorable of the standard row surfaces.
    // A custom translucent row can use SurgeTheme.readableInk after blending.
    final surface =
        [
          colors.background,
          colors.card,
          colors.elevatedCard,
          colors.selectedFill,
        ].reduce((a, b) {
          final lighter = a.computeLuminance() > b.computeLuminance();
          return lighter == dark ? a : b;
        });
    Color ink(Color color) => readableSurgeInk(color, surface);
    Color status(Color light, Color night) =>
        ink(harmonize(dark ? night : light));
    final source = Hct.fromInt(primary.toARGB32());
    Color tone(double hue, double chroma, double lightness) =>
        Color(Hct.from(hue, chroma, lightness).toInt());
    // Rotate all five dynamic hues together so even a warm seed keeps the
    // groups distinct. Constrain the latency hues to their functional ranges.
    Color strategy(double muted, double ocean, double offset) {
      if (gray) return ink(tone(muted, 21, dark ? 72 : 36));
      if (dynamicColor) {
        return ink(tone(source.hue + offset, 30, dark ? 76 : 38));
      }
      return ink(tone(ocean, 33, dark ? 78 : 39));
    }

    double shift(double hue, double limit) {
      final delta = (source.hue - hue + 540) % 360 - 180;
      return hue + (delta * .45).clamp(-limit, limit);
    }

    Color latency(int muted, int ocean, double hue, double limit) {
      if (!dynamicColor) return ink(Color(gray ? muted : ocean));
      return ink(tone(shift(hue, limit), 52, dark ? 77 : 40));
    }

    final url = gray
        ? ink(dark ? const Color(0xFF78CBB0) : const Color(0xFF12634D))
        : ink(primary);
    final idle = gray
        ? ink(dark ? const Color(0xFFB6B6AF) : const Color(0xFF565653))
        : status(const Color(0xFF506179), const Color(0xFFB1BFD1));
    final amber = status(const Color(0xFFA05B0D), const Color(0xFFF6B856));
    return SurgePalette._(
      start: switch (colors.family) {
        SurgeColorFamily.grayBlack => const Color(0xFF00735A),
        SurgeColorFamily.blueWhite => const Color(0xFF004C9F),
        SurgeColorFamily.dynamicColor => readableSurgeInk(
          tone(source.hue, source.chroma.clamp(28, 54), 32),
          Colors.white,
        ),
      },
      stop: switch (colors.family) {
        SurgeColorFamily.grayBlack => const Color(0xFFBD2943),
        SurgeColorFamily.blueWhite => const Color(0xFFB4175A),
        SurgeColorFamily.dynamicColor => readableSurgeInk(
          tone(shift(18, 14), 76, 39),
          Colors.white,
        ),
      },
      connected: switch (colors.family) {
        SurgeColorFamily.grayBlack => ink(
          dark ? const Color(0xFF87C8B8) : const Color(0xFF104B45),
        ),
        SurgeColorFamily.blueWhite => ink(
          dark ? const Color(0xFF69B4FF) : const Color(0xFF003F81),
        ),
        SurgeColorFamily.dynamicColor => ink(accent),
      },
      idle: idle,
      paused: amber,
      pausedFill: dark ? const Color(0xFF40321F) : const Color(0xFFFFEBC6),
      pausedMark: dark ? const Color(0xFFF6B856) : const Color(0xFFB06E12),
      pausedTitle: dark ? const Color(0xFFFFF5E6) : const Color(0xFF6B3A07),
      url: url,
      file: gray
          ? ink(primary)
          : status(const Color(0xFF006B76), const Color(0xFF70D4DA)),
      check: url,
      idleGlow: switch (colors.family) {
        SurgeColorFamily.grayBlack =>
          dark ? const Color(0xFF777879) : const Color(0xFFAFB0B0),
        SurgeColorFamily.blueWhite =>
          dark ? const Color(0xFF678399) : const Color(0xFFA2C3DC),
        SurgeColorFamily.dynamicColor => Color.lerp(idle, primary, .18)!,
      },
      connectedGlow: switch (colors.family) {
        SurgeColorFamily.grayBlack =>
          dark ? const Color(0xFF24695F) : const Color(0xFF236B60),
        SurgeColorFamily.blueWhite =>
          dark ? const Color(0xFF246DBB) : const Color(0xFF4099E2),
        SurgeColorFamily.dynamicColor => Color.lerp(primary, colors.card, .32)!,
      },
      latencyGood: dark
          ? latency(0xFF87C6AC, 0xFF37E2CB, 153, 20)
          : latency(0xFF16604C, 0xFF00786E, 153, 20),
      latencySlow: dark
          ? latency(0xFFE1AD70, 0xFFFFCA44, 73, 23)
          : latency(0xFF8E561C, 0xFF996600, 73, 23),
      latencyFailed: dark
          ? latency(0xFFDF9287, 0xFFFF779F, 14, 18)
          : latency(0xFFA33B2C, 0xFFCC1544, 14, 18),
      selector: strategy(186, 205, 0),
      urlTest: strategy(356, 275, -72),
      fallback: strategy(70, 355, 144),
      loadBalance: strategy(309, 310, 72),
      relay: strategy(260, 240, -144),
    );
  }

  static SurgePalette lerp(SurgePalette a, SurgePalette b, double t) {
    Color mix(Color first, Color last) => Color.lerp(first, last, t)!;
    return SurgePalette._(
      start: mix(a.start, b.start),
      stop: mix(a.stop, b.stop),
      connected: mix(a.connected, b.connected),
      idle: mix(a.idle, b.idle),
      paused: mix(a.paused, b.paused),
      pausedFill: mix(a.pausedFill, b.pausedFill),
      pausedMark: mix(a.pausedMark, b.pausedMark),
      pausedTitle: mix(a.pausedTitle, b.pausedTitle),
      url: mix(a.url, b.url),
      file: mix(a.file, b.file),
      check: mix(a.check, b.check),
      idleGlow: mix(a.idleGlow, b.idleGlow),
      connectedGlow: mix(a.connectedGlow, b.connectedGlow),
      latencyGood: mix(a.latencyGood, b.latencyGood),
      latencySlow: mix(a.latencySlow, b.latencySlow),
      latencyFailed: mix(a.latencyFailed, b.latencyFailed),
      selector: mix(a.selector, b.selector),
      urlTest: mix(a.urlTest, b.urlTest),
      fallback: mix(a.fallback, b.fallback),
      loadBalance: mix(a.loadBalance, b.loadBalance),
      relay: mix(a.relay, b.relay),
    );
  }
}

@immutable
class SurgeSemanticColors {
  const SurgeSemanticColors({
    required this.palette,
    required this.connected,
    required this.connecting,
    required this.disconnected,
    required this.paused,
    required this.error,
    required this.dashboardDynamicActive,
    required this.dashboardActiveGreen,
    required this.dashboardInactive,
    required this.dashboardInactiveVariant,
    required this.latencyGood,
    required this.latencyMedium,
    required this.latencyBad,
    required this.statusLightActive,
    required this.statusLightPaused,
    required this.statusLightError,
    required this.profileSelectionBorderFixed,
    required this.state,
  });

  factory SurgeSemanticColors.regular(
    SurgeColors colors, {
    SurgeStateColors? state,
  }) {
    return SurgeSemanticColors(
      palette: SurgePalette.fromColors(colors),
      connected: const Color(0xFF2FAA67),
      connecting: const Color(0xFF2FAA67),
      disconnected: colors.textSecondary,
      paused: const Color(0xFFDC851B),
      error: colors.red,
      dashboardDynamicActive: const Color(0xFFA06B3B),
      dashboardActiveGreen: const Color(0xFF5BA66A),
      dashboardInactive: const Color(0xFF858681),
      dashboardInactiveVariant: const Color(0xFFA5A6A1),
      latencyGood: const Color(0xFFADDFAD),
      latencyMedium: const Color(0xFFF1C892),
      latencyBad: const Color(0xFFFFBBBD),
      statusLightActive: const Color(0xFF7BFFB2),
      statusLightPaused: const Color(0xFFFF9500),
      statusLightError: const Color(0xFFFF8A80),
      profileSelectionBorderFixed: const Color(0xFFD8DAE0),
      state:
          state ??
          SurgeStateColors(
            toggleActive: colors.primary,
            onToggleActive: colors.onPrimary,
            heroStart: colors.green,
            heroPause: colors.orange,
            heroStop: colors.red,
            onHeroAction: Colors.white,
            // Dynamic-colour themes have no fixed pairing, so they fall back
            // to the peacock-teal default used by the neutral preset.
            heroLink: const Color(0xFF0C7C71),
          ),
    );
  }

  final SurgePalette palette;
  final Color connected;
  final Color connecting;
  final Color disconnected;
  final Color paused;
  final Color error;
  final Color dashboardDynamicActive;
  final Color dashboardActiveGreen;
  final Color dashboardInactive;
  final Color dashboardInactiveVariant;
  final Color latencyGood;
  final Color latencyMedium;
  final Color latencyBad;
  final Color statusLightActive;
  final Color statusLightPaused;
  final Color statusLightError;
  final Color profileSelectionBorderFixed;
  final SurgeStateColors state;

  static SurgeSemanticColors lerp(
    SurgeSemanticColors a,
    SurgeSemanticColors b,
    double t,
  ) {
    return SurgeSemanticColors(
      palette: SurgePalette.lerp(a.palette, b.palette, t),
      connected: Color.lerp(a.connected, b.connected, t)!,
      connecting: Color.lerp(a.connecting, b.connecting, t)!,
      disconnected: Color.lerp(a.disconnected, b.disconnected, t)!,
      paused: Color.lerp(a.paused, b.paused, t)!,
      error: Color.lerp(a.error, b.error, t)!,
      dashboardDynamicActive: Color.lerp(
        a.dashboardDynamicActive,
        b.dashboardDynamicActive,
        t,
      )!,
      dashboardActiveGreen: Color.lerp(
        a.dashboardActiveGreen,
        b.dashboardActiveGreen,
        t,
      )!,
      dashboardInactive: Color.lerp(
        a.dashboardInactive,
        b.dashboardInactive,
        t,
      )!,
      dashboardInactiveVariant: Color.lerp(
        a.dashboardInactiveVariant,
        b.dashboardInactiveVariant,
        t,
      )!,
      latencyGood: Color.lerp(a.latencyGood, b.latencyGood, t)!,
      latencyMedium: Color.lerp(a.latencyMedium, b.latencyMedium, t)!,
      latencyBad: Color.lerp(a.latencyBad, b.latencyBad, t)!,
      statusLightActive: Color.lerp(
        a.statusLightActive,
        b.statusLightActive,
        t,
      )!,
      statusLightPaused: Color.lerp(
        a.statusLightPaused,
        b.statusLightPaused,
        t,
      )!,
      statusLightError: Color.lerp(a.statusLightError, b.statusLightError, t)!,
      profileSelectionBorderFixed: Color.lerp(
        a.profileSelectionBorderFixed,
        b.profileSelectionBorderFixed,
        t,
      )!,
      state: SurgeStateColors.lerp(a.state, b.state, t),
    );
  }
}
