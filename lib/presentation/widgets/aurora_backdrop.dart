import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/presentation/widgets/wallpaper_loader_stub.dart'
    if (dart.library.io) 'package:odot/presentation/widgets/wallpaper_loader_io.dart'
    as wallpaper_loader;

/// Ambient backdrop layered behind all translucent ODOT glass surfaces.
///
/// Renders either the AllDotStudios Royal Purple & Orchid Magenta diffused
/// aurora orbs over the theme canvas, or a blurred custom local gallery photo
/// when `Wallpaper Glass` is active.
class AuroraBackdrop extends StatelessWidget {
  const AuroraBackdrop({
    super.key,
    required this.theme,
    required this.capabilities,
    required this.child,
    this.wallpaperPath,
    this.isActionMode = false,
    this.isLive = false,
  });

  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final Widget child;
  final String? wallpaperPath;
  final bool isActionMode;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final hasWallpaper = theme.preset == OdotThemePreset.wallpaperGlass &&
        wallpaperPath != null &&
        wallpaperPath!.isNotEmpty &&
        wallpaper_loader.wallpaperExists(wallpaperPath!);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Base canvas gradient
        AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [theme.canvasTop, theme.canvasBottom],
            ),
          ),
        ),

        // Optional blurred wallpaper layer
        if (hasWallpaper)
          Positioned.fill(
            child: _WallpaperLayer(
              path: wallpaperPath!,
              supportsBlur: capabilities.supportsLiveBlur,
            ),
          ),

        // Diffused top-left Royal Purple orb (breathes subtly on mode change)
        AnimatedAlign(
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeInOutSine,
          alignment:
              isActionMode ? const Alignment(-0.85, -0.78) : const Alignment(-1.05, -0.90),
          child: IgnorePointer(
            child: Container(
              width: 340,
              height: 340,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    theme.orbTopLeft,
                    theme.orbTopLeft.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Diffused bottom-right Orchid Magenta orb
        AnimatedAlign(
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeInOutSine,
          alignment:
              isActionMode ? const Alignment(0.95, 0.72) : const Alignment(1.10, 0.92),
          child: IgnorePointer(
            child: Container(
              width: 360,
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    theme.orbBottomRight,
                    theme.orbBottomRight.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Subtle lower-center crimson/magenta bloom when ● Live is active
        AnimatedOpacity(
          duration: const Duration(milliseconds: 280),
          opacity: isLive ? 1.0 : 0.0,
          child: Align(
            alignment: const Alignment(0, 0.96),
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      OdotGlassPalette.studioCrimson.withValues(alpha: 0.14),
                      OdotGlassPalette.orchidMagenta.withValues(alpha: 0.06),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // Foreground UI
        child,
      ],
    );
  }
}

class _WallpaperLayer extends StatelessWidget {
  const _WallpaperLayer({
    required this.path,
    required this.supportsBlur,
  });

  final String path;
  final bool supportsBlur;

  @override
  Widget build(BuildContext context) {
    final image = wallpaper_loader.buildWallpaperImage(path);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (supportsBlur)
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: image,
          )
        else
          image,
        Container(
          color: OdotGlassPalette.obsidianNavy.withValues(
            alpha: supportsBlur ? 0.36 : 0.62,
          ),
        ),
      ],
    );
  }
}
