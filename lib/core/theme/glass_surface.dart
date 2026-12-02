import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';

/// Tracks whether an ancestor [OdotGlassSurface] already applied a
/// [BackdropFilter], preventing illegal nested GPU blur passes.
class _GlassBlurScope extends InheritedWidget {
  const _GlassBlurScope({
    required this.hasBlurAncestor,
    required super.child,
  });

  final bool hasBlurAncestor;

  static bool of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_GlassBlurScope>()
            ?.hasBlurAncestor ??
        false;
  }

  @override
  bool updateShouldNotify(_GlassBlurScope oldWidget) {
    return hasBlurAncestor != oldWidget.hasBlurAncestor;
  }
}

/// Transparency-first frosted glass surface.
///
/// Renders a GPU [BackdropFilter] (`sigma: 18–22`) with a `1px` diagonal
/// specular gradient border on capable devices, and automatically degrades to a
/// zero-blur translucent gradient surface on low-RAM / legacy OS devices or
/// when nested inside an existing glass blur layer.
class OdotGlassSurface extends StatelessWidget {
  const OdotGlassSurface({
    super.key,
    required this.child,
    required this.borderRadius,
    required this.gradientColors,
    required this.borderColors,
    this.blurSigma = 20,
    this.borderWidth = 1.1,
    this.baseTint,
    this.legacyFallbackColors,
    this.shadows,
    this.padding,
    this.width,
    this.height,
    this.capabilities,
    this.enableBlur = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final List<Color> gradientColors;
  final List<Color> borderColors;
  final double blurSigma;
  final double borderWidth;
  final Color? baseTint;
  final List<Color>? legacyFallbackColors;
  final List<BoxShadow>? shadows;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final DeviceCapabilities? capabilities;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    final hasBlurAncestor = _GlassBlurScope.of(context);
    final caps = capabilities ?? const DeviceCapabilities.modern();
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final effectiveBlurSigma = blurSigma <= 0
        ? 0.0
        : blurSigma.clamp(18.0, 22.0);
    final useLiveBlur = enableBlur &&
        caps.supportsLiveBlur &&
        !hasBlurAncestor &&
        !highContrast &&
        effectiveBlurSigma > 0;

    final effectiveFillColors = useLiveBlur
        ? gradientColors
        : (legacyFallbackColors ?? _boostAlphaForFallback(gradientColors));
    // Pre-blended legacy fallback gradients already include the base tint;
    // avoid double-compositing `baseTint` underneath them on legacy devices.
    final effectiveBaseTint =
        (!useLiveBlur && legacyFallbackColors != null) ? null : baseTint;

    final surfaceBody = CustomPaint(
      painter: _SpecularBorderPainter(
        borderRadius: borderRadius,
        borderWidth: borderWidth,
        colors: borderColors,
      ),
      child: Container(
        width: width,
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          color: effectiveBaseTint,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: effectiveFillColors,
          ),
        ),
        child: child,
      ),
    );

    final Widget clipped = RepaintBoundary(
      child: ClipRRect(
        borderRadius: borderRadius,
        child: useLiveBlur
            ? BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: effectiveBlurSigma,
                  sigmaY: effectiveBlurSigma,
                ),
                child: _GlassBlurScope(
                  hasBlurAncestor: true,
                  child: surfaceBody,
                ),
              )
            : surfaceBody,
      ),
    );

    if (shadows == null || shadows!.isEmpty) {
      return clipped;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows,
      ),
      child: clipped,
    );
  }

  List<Color> _boostAlphaForFallback(List<Color> colors) {
    return colors
        .map(
          (color) => color.withValues(
            alpha: (color.a * 2.2).clamp(0.24, 0.88),
          ),
        )
        .toList(growable: false);
  }
}

/// Alias matching `glass_surface.dart` naming in the architecture doc.
typedef GlassSurface = OdotGlassSurface;

class _SpecularBorderPainter extends CustomPainter {
  const _SpecularBorderPainter({
    required this.borderRadius,
    required this.borderWidth,
    required this.colors,
  });

  final BorderRadius borderRadius;
  final double borderWidth;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || borderWidth <= 0 || colors.isEmpty) return;

    final rect = Offset.zero & size;
    final inset = borderWidth / 2;
    final rrect = borderRadius.toRRect(rect).deflate(inset);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors.length >= 2 ? colors : [colors.first, colors.first],
      ).createShader(rect);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_SpecularBorderPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.colors != colors;
  }
}
