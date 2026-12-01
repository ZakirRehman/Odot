import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';

/// 18x18 circular soft character limit progress ring (`280` characters).
class CharacterRing extends StatelessWidget {
  const CharacterRing({
    super.key,
    required this.characterCount,
    this.softLimit = 280,
    this.size = 18,
  });

  final int characterCount;
  final int softLimit;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = context.odotTheme;
    final progress = (characterCount / softLimit).clamp(0.0, 1.0);
    final isOverLimit = characterCount >= softLimit;

    return Semantics(
      label: '$characterCount of $softLimit characters',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _CharacterRingPainter(
            progress: progress,
            trackColor: theme.ringTrackColor,
            startColor:
                isOverLimit ? OdotGlassPalette.studioCrimson : theme.ringActiveStart,
            endColor:
                isOverLimit ? OdotGlassPalette.studioCrimson : theme.ringActiveEnd,
            isOverLimit: isOverLimit,
          ),
        ),
      ),
    );
  }
}

class _CharacterRingPainter extends CustomPainter {
  const _CharacterRingPainter({
    required this.progress,
    required this.trackColor,
    required this.startColor,
    required this.endColor,
    required this.isOverLimit,
  });

  final double progress;
  final Color trackColor;
  final Color startColor;
  final Color endColor;
  final bool isOverLimit;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 2.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = isOverLimit
          ? OdotGlassPalette.studioCrimson.withValues(alpha: 0.28)
          : trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;

    final sweepAngle = 2 * math.pi * progress;
    final activePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 3 * math.pi / 2,
        colors: [startColor, endColor, startColor],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);

    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweepAngle,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(_CharacterRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.startColor != startColor ||
        oldDelegate.endColor != endColor ||
        oldDelegate.isOverLimit != isOverLimit;
  }
}
