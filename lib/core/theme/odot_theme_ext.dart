import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:odot/core/theme/odot_palette.dart';

/// Swappable translucent glass theme presets.
enum OdotThemePreset {
  studioObsidian('studio_obsidian', 'Studio Obsidian'),
  studioFrost('studio_frost', 'Studio Frost'),
  stealthGlass('stealth_glass', 'Stealth Glass'),
  wallpaperGlass('wallpaper_glass', 'Wallpaper Glass');

  const OdotThemePreset(this.id, this.label);

  final String id;
  final String label;

  static OdotThemePreset fromId(String? id) {
    return OdotThemePreset.values.firstWhere(
      (preset) => preset.id == id,
      orElse: () => OdotThemePreset.studioObsidian,
    );
  }
}

/// Typography families selectable in the `...` menu.
enum OdotFontStyle {
  sans('sans', 'Sans'),
  mono('mono', 'Mono'),
  serif('serif', 'Serif');

  const OdotFontStyle(this.id, this.label);

  final String id;
  final String label;

  static OdotFontStyle fromId(String? id) {
    return OdotFontStyle.values.firstWhere(
      (style) => style.id == id,
      orElse: () => OdotFontStyle.sans,
    );
  }

  String? get fontFamily => switch (this) {
        OdotFontStyle.sans => null,
        OdotFontStyle.mono => 'monospace',
        OdotFontStyle.serif => 'serif',
      };

  List<String>? get fontFamilyFallback => switch (this) {
        OdotFontStyle.sans => null,
        OdotFontStyle.mono => const ['Courier New', 'Menlo'],
        OdotFontStyle.serif => const ['Georgia', 'Times New Roman'],
      };
}

/// Complete transparent glass theme tokens injected via `ThemeData.extensions`.
@immutable
class OdotThemeExtension extends ThemeExtension<OdotThemeExtension> {
  const OdotThemeExtension({
    required this.preset,
    required this.brightness,
    required this.canvasTop,
    required this.canvasBottom,
    required this.orbTopLeft,
    required this.orbBottomRight,
    required this.cardGradientTopLeft,
    required this.cardGradientBottomRight,
    required this.cardLegacyFallbackTop,
    required this.cardLegacyFallbackBottom,
    required this.cardBorderTopLeft,
    required this.cardBorderBottomRight,
    required this.cardFocusBorder,
    required this.cardBlurSigma,
    required this.controlBlurSigma,
    required this.buttonFrostTopLeft,
    required this.buttonFrostBottomRight,
    required this.buttonBorderTopLeft,
    required this.buttonBorderBottomRight,
    required this.donePillTopLeft,
    required this.donePillBottomRight,
    required this.donePillBaseTint,
    required this.donePillBorderTopLeft,
    required this.donePillBorderBottomRight,
    required this.liveActiveTopLeft,
    required this.liveActiveBottomRight,
    required this.liveActiveBaseTint,
    required this.liveActiveBorder,
    required this.liveActiveGlow,
    required this.sheetBackgroundTint,
    required this.sheetBorderColor,
    required this.primaryInk,
    required this.secondaryInk,
    required this.placeholderInk,
    required this.buttonInk,
    required this.ringTrackColor,
    required this.ringActiveStart,
    required this.ringActiveEnd,
    required this.liveDotCrimson,
  });

  final OdotThemePreset preset;
  final Brightness brightness;
  final Color canvasTop;
  final Color canvasBottom;
  final Color orbTopLeft;
  final Color orbBottomRight;

  final Color cardGradientTopLeft;
  final Color cardGradientBottomRight;
  final Color cardLegacyFallbackTop;
  final Color cardLegacyFallbackBottom;
  final Color cardBorderTopLeft;
  final Color cardBorderBottomRight;
  final Color cardFocusBorder;
  final double cardBlurSigma;
  final double controlBlurSigma;

  final Color buttonFrostTopLeft;
  final Color buttonFrostBottomRight;
  final Color buttonBorderTopLeft;
  final Color buttonBorderBottomRight;

  final Color donePillTopLeft;
  final Color donePillBottomRight;
  final Color donePillBaseTint;
  final Color donePillBorderTopLeft;
  final Color donePillBorderBottomRight;

  final Color liveActiveTopLeft;
  final Color liveActiveBottomRight;
  final Color liveActiveBaseTint;
  final Color liveActiveBorder;
  final Color liveActiveGlow;

  final Color sheetBackgroundTint;
  final Color sheetBorderColor;

  final Color primaryInk;
  final Color secondaryInk;
  final Color placeholderInk;
  final Color buttonInk;

  final Color ringTrackColor;
  final Color ringActiveStart;
  final Color ringActiveEnd;
  final Color liveDotCrimson;

  bool get isLight => brightness == Brightness.light;

  /// Studio Obsidian (Signature Default — AllDotStudios Dark Glass).
  factory OdotThemeExtension.studioObsidian() {
    return OdotThemeExtension(
      preset: OdotThemePreset.studioObsidian,
      brightness: Brightness.dark,
      canvasTop: OdotGlassPalette.obsidianNavy,
      canvasBottom: const Color(0xFF0A0E1C),
      orbTopLeft: OdotGlassPalette.royalPurple.withValues(alpha: 0.24),
      orbBottomRight: OdotGlassPalette.orchidMagenta.withValues(alpha: 0.16),
      cardGradientTopLeft: Color.alphaBlend(
        OdotGlassPalette.electricViolet.withValues(alpha: 0.05),
        OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.10),
      ),
      cardGradientBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.05),
      cardLegacyFallbackTop: const Color(0xCC181B34),
      cardLegacyFallbackBottom: const Color(0xCC12162B),
      cardBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.30),
      cardBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.26),
      cardFocusBorder:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.55),
      cardBlurSigma: 22,
      controlBlurSigma: 18,
      buttonFrostTopLeft: Color.alphaBlend(
        OdotGlassPalette.electricViolet.withValues(alpha: 0.12),
        OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.09),
      ),
      buttonFrostBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.06),
      buttonBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.26),
      buttonBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.32),
      donePillTopLeft:
          OdotGlassPalette.royalPurple.withValues(alpha: 0.42),
      donePillBottomRight:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.34),
      donePillBaseTint:
          OdotGlassPalette.obsidianNavy.withValues(alpha: 0.55),
      donePillBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.32),
      donePillBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.48),
      liveActiveTopLeft:
          OdotGlassPalette.royalPurple.withValues(alpha: 0.36),
      liveActiveBottomRight:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.28),
      liveActiveBaseTint:
          OdotGlassPalette.obsidianNavy.withValues(alpha: 0.68),
      liveActiveBorder:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.55),
      liveActiveGlow:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.20),
      sheetBackgroundTint: Color.alphaBlend(
        OdotGlassPalette.royalPurple.withValues(alpha: 0.22),
        OdotGlassPalette.obsidianNavy.withValues(alpha: 0.78),
      ),
      sheetBorderColor:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.36),
      primaryInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.95),
      secondaryInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.64),
      placeholderInk:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.34),
      buttonInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.96),
      ringTrackColor:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.22),
      ringActiveStart: OdotGlassPalette.electricViolet,
      ringActiveEnd: OdotGlassPalette.orchidMagenta,
      liveDotCrimson: OdotGlassPalette.studioCrimson,
    );
  }

  /// Studio Frost (Daylight Translucent Glass).
  factory OdotThemeExtension.studioFrost() {
    return OdotThemeExtension(
      preset: OdotThemePreset.studioFrost,
      brightness: Brightness.light,
      canvasTop: OdotGlassPalette.frostCanvasTop,
      canvasBottom: OdotGlassPalette.frostCanvasBottom,
      orbTopLeft: OdotGlassPalette.electricViolet.withValues(alpha: 0.16),
      orbBottomRight: OdotGlassPalette.orchidMagenta.withValues(alpha: 0.18),
      cardGradientTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.42),
      cardGradientBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.26),
      cardLegacyFallbackTop: const Color(0xDCF7F4FD),
      cardLegacyFallbackBottom: const Color(0xCCEFE9FB),
      cardBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.85),
      cardBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.34),
      cardFocusBorder:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.55),
      cardBlurSigma: 20,
      controlBlurSigma: 18,
      buttonFrostTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.48),
      buttonFrostBottomRight:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.12),
      buttonBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.85),
      buttonBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.35),
      donePillTopLeft:
          OdotGlassPalette.royalPurple.withValues(alpha: 0.56),
      donePillBottomRight:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.46),
      donePillBaseTint:
          OdotGlassPalette.obsidianNavy.withValues(alpha: 0.62),
      donePillBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.60),
      donePillBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.52),
      liveActiveTopLeft:
          OdotGlassPalette.royalPurple.withValues(alpha: 0.50),
      liveActiveBottomRight:
          OdotGlassPalette.electricViolet.withValues(alpha: 0.40),
      liveActiveBaseTint:
          OdotGlassPalette.obsidianNavy.withValues(alpha: 0.72),
      liveActiveBorder:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.65),
      liveActiveGlow:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.24),
      sheetBackgroundTint:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.72),
      sheetBorderColor:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.34),
      primaryInk: OdotGlassPalette.obsidianNavy.withValues(alpha: 0.94),
      secondaryInk: OdotGlassPalette.obsidianNavy.withValues(alpha: 0.60),
      placeholderInk: OdotGlassPalette.obsidianNavy.withValues(alpha: 0.38),
      buttonInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.98),
      ringTrackColor: OdotGlassPalette.obsidianNavy.withValues(alpha: 0.18),
      ringActiveStart: OdotGlassPalette.royalPurple,
      ringActiveEnd: OdotGlassPalette.orchidMagenta,
      liveDotCrimson: OdotGlassPalette.studioCrimson,
    );
  }

  /// Stealth Glass (Ultra-Minimal Monochrome Glass).
  factory OdotThemeExtension.stealthGlass() {
    return OdotThemeExtension(
      preset: OdotThemePreset.stealthGlass,
      brightness: Brightness.dark,
      canvasTop: OdotGlassPalette.stealthCanvas,
      canvasBottom: const Color(0xFF06070B),
      orbTopLeft: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.05),
      orbBottomRight: const Color(0xFF8C96B2).withValues(alpha: 0.06),
      cardGradientTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.08),
      cardGradientBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.035),
      cardLegacyFallbackTop: const Color(0xCC13161E),
      cardLegacyFallbackBottom: const Color(0xCC0D0F15),
      cardBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.24),
      cardBorderBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.10),
      cardFocusBorder:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.42),
      cardBlurSigma: 20,
      controlBlurSigma: 18,
      buttonFrostTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.09),
      buttonFrostBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.04),
      buttonBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.24),
      buttonBorderBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.12),
      donePillTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.14),
      donePillBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.07),
      donePillBaseTint: const Color(0xB3090B11),
      donePillBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.30),
      donePillBorderBottomRight:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.14),
      liveActiveTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.14),
      liveActiveBottomRight:
          OdotGlassPalette.studioCrimson.withValues(alpha: 0.10),
      liveActiveBaseTint: const Color(0xBA090B11),
      liveActiveBorder:
          OdotGlassPalette.studioCrimson.withValues(alpha: 0.45),
      liveActiveGlow:
          OdotGlassPalette.studioCrimson.withValues(alpha: 0.16),
      sheetBackgroundTint: const Color(0xD60D1017),
      sheetBorderColor:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.18),
      primaryInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.94),
      secondaryInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.58),
      placeholderInk:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.32),
      buttonInk: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.96),
      ringTrackColor:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.20),
      ringActiveStart: OdotGlassPalette.pureFrostWhite,
      ringActiveEnd: OdotGlassPalette.orchidMagenta,
      liveDotCrimson: OdotGlassPalette.studioCrimson,
    );
  }

  /// Wallpaper Glass (Custom Photo Backdrop with high-contrast smoked glass).
  factory OdotThemeExtension.wallpaperGlass() {
    final obsidian = OdotThemeExtension.studioObsidian();
    return obsidian.copyWith(
      preset: OdotThemePreset.wallpaperGlass,
      cardGradientTopLeft: Color.alphaBlend(
        OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.12),
        OdotGlassPalette.obsidianNavy.withValues(alpha: 0.36),
      ),
      cardGradientBottomRight:
          OdotGlassPalette.obsidianNavy.withValues(alpha: 0.30),
      cardBorderTopLeft:
          OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.36),
      cardBorderBottomRight:
          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.32),
      cardBlurSigma: 22,
    );
  }

  factory OdotThemeExtension.fromPreset(OdotThemePreset preset) {
    return switch (preset) {
      OdotThemePreset.studioObsidian => OdotThemeExtension.studioObsidian(),
      OdotThemePreset.studioFrost => OdotThemeExtension.studioFrost(),
      OdotThemePreset.stealthGlass => OdotThemeExtension.stealthGlass(),
      OdotThemePreset.wallpaperGlass => OdotThemeExtension.wallpaperGlass(),
    };
  }

  @override
  OdotThemeExtension copyWith({
    OdotThemePreset? preset,
    Brightness? brightness,
    Color? canvasTop,
    Color? canvasBottom,
    Color? orbTopLeft,
    Color? orbBottomRight,
    Color? cardGradientTopLeft,
    Color? cardGradientBottomRight,
    Color? cardLegacyFallbackTop,
    Color? cardLegacyFallbackBottom,
    Color? cardBorderTopLeft,
    Color? cardBorderBottomRight,
    Color? cardFocusBorder,
    double? cardBlurSigma,
    double? controlBlurSigma,
    Color? buttonFrostTopLeft,
    Color? buttonFrostBottomRight,
    Color? buttonBorderTopLeft,
    Color? buttonBorderBottomRight,
    Color? donePillTopLeft,
    Color? donePillBottomRight,
    Color? donePillBaseTint,
    Color? donePillBorderTopLeft,
    Color? donePillBorderBottomRight,
    Color? liveActiveTopLeft,
    Color? liveActiveBottomRight,
    Color? liveActiveBaseTint,
    Color? liveActiveBorder,
    Color? liveActiveGlow,
    Color? sheetBackgroundTint,
    Color? sheetBorderColor,
    Color? primaryInk,
    Color? secondaryInk,
    Color? placeholderInk,
    Color? buttonInk,
    Color? ringTrackColor,
    Color? ringActiveStart,
    Color? ringActiveEnd,
    Color? liveDotCrimson,
  }) {
    return OdotThemeExtension(
      preset: preset ?? this.preset,
      brightness: brightness ?? this.brightness,
      canvasTop: canvasTop ?? this.canvasTop,
      canvasBottom: canvasBottom ?? this.canvasBottom,
      orbTopLeft: orbTopLeft ?? this.orbTopLeft,
      orbBottomRight: orbBottomRight ?? this.orbBottomRight,
      cardGradientTopLeft: cardGradientTopLeft ?? this.cardGradientTopLeft,
      cardGradientBottomRight:
          cardGradientBottomRight ?? this.cardGradientBottomRight,
      cardLegacyFallbackTop:
          cardLegacyFallbackTop ?? this.cardLegacyFallbackTop,
      cardLegacyFallbackBottom:
          cardLegacyFallbackBottom ?? this.cardLegacyFallbackBottom,
      cardBorderTopLeft: cardBorderTopLeft ?? this.cardBorderTopLeft,
      cardBorderBottomRight:
          cardBorderBottomRight ?? this.cardBorderBottomRight,
      cardFocusBorder: cardFocusBorder ?? this.cardFocusBorder,
      cardBlurSigma: cardBlurSigma ?? this.cardBlurSigma,
      controlBlurSigma: controlBlurSigma ?? this.controlBlurSigma,
      buttonFrostTopLeft: buttonFrostTopLeft ?? this.buttonFrostTopLeft,
      buttonFrostBottomRight:
          buttonFrostBottomRight ?? this.buttonFrostBottomRight,
      buttonBorderTopLeft: buttonBorderTopLeft ?? this.buttonBorderTopLeft,
      buttonBorderBottomRight:
          buttonBorderBottomRight ?? this.buttonBorderBottomRight,
      donePillTopLeft: donePillTopLeft ?? this.donePillTopLeft,
      donePillBottomRight: donePillBottomRight ?? this.donePillBottomRight,
      donePillBaseTint: donePillBaseTint ?? this.donePillBaseTint,
      donePillBorderTopLeft:
          donePillBorderTopLeft ?? this.donePillBorderTopLeft,
      donePillBorderBottomRight:
          donePillBorderBottomRight ?? this.donePillBorderBottomRight,
      liveActiveTopLeft: liveActiveTopLeft ?? this.liveActiveTopLeft,
      liveActiveBottomRight:
          liveActiveBottomRight ?? this.liveActiveBottomRight,
      liveActiveBaseTint: liveActiveBaseTint ?? this.liveActiveBaseTint,
      liveActiveBorder: liveActiveBorder ?? this.liveActiveBorder,
      liveActiveGlow: liveActiveGlow ?? this.liveActiveGlow,
      sheetBackgroundTint: sheetBackgroundTint ?? this.sheetBackgroundTint,
      sheetBorderColor: sheetBorderColor ?? this.sheetBorderColor,
      primaryInk: primaryInk ?? this.primaryInk,
      secondaryInk: secondaryInk ?? this.secondaryInk,
      placeholderInk: placeholderInk ?? this.placeholderInk,
      buttonInk: buttonInk ?? this.buttonInk,
      ringTrackColor: ringTrackColor ?? this.ringTrackColor,
      ringActiveStart: ringActiveStart ?? this.ringActiveStart,
      ringActiveEnd: ringActiveEnd ?? this.ringActiveEnd,
      liveDotCrimson: liveDotCrimson ?? this.liveDotCrimson,
    );
  }

  @override
  OdotThemeExtension lerp(
    covariant ThemeExtension<OdotThemeExtension>? other,
    double t,
  ) {
    if (other is! OdotThemeExtension) return this;
    return OdotThemeExtension(
      preset: t < 0.5 ? preset : other.preset,
      brightness: t < 0.5 ? brightness : other.brightness,
      canvasTop: Color.lerp(canvasTop, other.canvasTop, t)!,
      canvasBottom: Color.lerp(canvasBottom, other.canvasBottom, t)!,
      orbTopLeft: Color.lerp(orbTopLeft, other.orbTopLeft, t)!,
      orbBottomRight: Color.lerp(orbBottomRight, other.orbBottomRight, t)!,
      cardGradientTopLeft:
          Color.lerp(cardGradientTopLeft, other.cardGradientTopLeft, t)!,
      cardGradientBottomRight: Color.lerp(
          cardGradientBottomRight, other.cardGradientBottomRight, t)!,
      cardLegacyFallbackTop: Color.lerp(
          cardLegacyFallbackTop, other.cardLegacyFallbackTop, t)!,
      cardLegacyFallbackBottom: Color.lerp(
          cardLegacyFallbackBottom, other.cardLegacyFallbackBottom, t)!,
      cardBorderTopLeft:
          Color.lerp(cardBorderTopLeft, other.cardBorderTopLeft, t)!,
      cardBorderBottomRight:
          Color.lerp(cardBorderBottomRight, other.cardBorderBottomRight, t)!,
      cardFocusBorder: Color.lerp(cardFocusBorder, other.cardFocusBorder, t)!,
      cardBlurSigma: lerpDouble(cardBlurSigma, other.cardBlurSigma, t)!,
      controlBlurSigma:
          lerpDouble(controlBlurSigma, other.controlBlurSigma, t)!,
      buttonFrostTopLeft:
          Color.lerp(buttonFrostTopLeft, other.buttonFrostTopLeft, t)!,
      buttonFrostBottomRight: Color.lerp(
          buttonFrostBottomRight, other.buttonFrostBottomRight, t)!,
      buttonBorderTopLeft:
          Color.lerp(buttonBorderTopLeft, other.buttonBorderTopLeft, t)!,
      buttonBorderBottomRight: Color.lerp(
          buttonBorderBottomRight, other.buttonBorderBottomRight, t)!,
      donePillTopLeft:
          Color.lerp(donePillTopLeft, other.donePillTopLeft, t)!,
      donePillBottomRight:
          Color.lerp(donePillBottomRight, other.donePillBottomRight, t)!,
      donePillBaseTint:
          Color.lerp(donePillBaseTint, other.donePillBaseTint, t)!,
      donePillBorderTopLeft: Color.lerp(
          donePillBorderTopLeft, other.donePillBorderTopLeft, t)!,
      donePillBorderBottomRight: Color.lerp(
          donePillBorderBottomRight, other.donePillBorderBottomRight, t)!,
      liveActiveTopLeft:
          Color.lerp(liveActiveTopLeft, other.liveActiveTopLeft, t)!,
      liveActiveBottomRight: Color.lerp(
          liveActiveBottomRight, other.liveActiveBottomRight, t)!,
      liveActiveBaseTint:
          Color.lerp(liveActiveBaseTint, other.liveActiveBaseTint, t)!,
      liveActiveBorder:
          Color.lerp(liveActiveBorder, other.liveActiveBorder, t)!,
      liveActiveGlow: Color.lerp(liveActiveGlow, other.liveActiveGlow, t)!,
      sheetBackgroundTint:
          Color.lerp(sheetBackgroundTint, other.sheetBackgroundTint, t)!,
      sheetBorderColor:
          Color.lerp(sheetBorderColor, other.sheetBorderColor, t)!,
      primaryInk: Color.lerp(primaryInk, other.primaryInk, t)!,
      secondaryInk: Color.lerp(secondaryInk, other.secondaryInk, t)!,
      placeholderInk: Color.lerp(placeholderInk, other.placeholderInk, t)!,
      buttonInk: Color.lerp(buttonInk, other.buttonInk, t)!,
      ringTrackColor: Color.lerp(ringTrackColor, other.ringTrackColor, t)!,
      ringActiveStart:
          Color.lerp(ringActiveStart, other.ringActiveStart, t)!,
      ringActiveEnd: Color.lerp(ringActiveEnd, other.ringActiveEnd, t)!,
      liveDotCrimson: Color.lerp(liveDotCrimson, other.liveDotCrimson, t)!,
    );
  }
}

/// Alias matching `OdotGlassTheme` references in the specification docs.
typedef OdotGlassTheme = OdotThemeExtension;

extension OdotThemeContextX on BuildContext {
  OdotThemeExtension get odotTheme =>
      Theme.of(this).extension<OdotThemeExtension>() ??
      OdotThemeExtension.studioObsidian();
}
