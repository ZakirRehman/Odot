import 'package:flutter/material.dart';

/// AllDotStudios brand color swatches extracted for ODOT's transparency-first
/// frosted glass surfaces. Never apply opaque flat fills to foreground cards
/// or action controls.
abstract final class OdotGlassPalette {
  /// Obsidian Navy — controller eyes/mouth, deep canvas base & smoked pills.
  static const Color obsidianNavy = Color(0xFF0E1324);

  /// Royal Purple — lower-left shadow contour & top-left ambient aurora orb.
  static const Color royalPurple = Color(0xFF581DB8);

  /// Electric Violet — mid-body gradient, glass tint & active focus ring.
  static const Color electricViolet = Color(0xFF8A38D9);

  /// Orchid Magenta — top-right specular highlight & diagonal glass rim.
  static const Color orchidMagenta = Color(0xFFEC72F7);

  /// Studio Crimson — controller tongue accent, reserved strictly for `● Live`.
  static const Color studioCrimson = Color(0xFFE12222);

  /// Pure Frost White — D-pad/eye catchlight, glass base & primary ink.
  static const Color pureFrostWhite = Color(0xFFFFFFFF);

  /// Stealth Glass near-black backdrop base.
  static const Color stealthCanvas = Color(0xFF090B11);

  /// Studio Frost daylight lavender-silver mist gradient endpoints.
  static const Color frostCanvasTop = Color(0xFFF4F0FC);
  static const Color frostCanvasBottom = Color(0xFFE6DDF7);

  // Canonical alias names from specification documents.
  static const Color canvasBase = obsidianNavy;
  static const Color auroraPurple = royalPurple;
  static const Color auroraMagenta = orchidMagenta;
  static const Color glassVioletTint = electricViolet;
  static const Color glassFrostWhite = pureFrostWhite;
  static const Color smokedPillFill = obsidianNavy;
  static const Color liveDotCrimson = studioCrimson;
}

/// Alias matching `odot_palette.dart` naming in the architecture doc.
typedef OdotPalette = OdotGlassPalette;
