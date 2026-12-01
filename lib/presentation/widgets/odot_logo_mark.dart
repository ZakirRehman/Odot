import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:odot/core/theme/odot_palette.dart';

/// Shared ODOT spring physics specification (`mass: 1.0, stiffness: 320.0, damping: 22.0`).
const SpringDescription kOdotSpringDescription = SpringDescription(
  mass: 1.0,
  stiffness: 320.0,
  damping: 22.0,
);

/// Curve backed by Flutter's [SpringSimulation] for tactile liquid-glass transitions.
class OdotSpringCurve extends Curve {
  OdotSpringCurve({
    SpringDescription spring = kOdotSpringDescription,
    this.totalSeconds = 0.55,
  }) : _simulation = SpringSimulation(spring, 0.0, 1.0, 0.0);

  final SpringSimulation _simulation;
  final double totalSeconds;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _simulation.x(t * totalSeconds);
  }
}

/// Vector ODOT brand mark painting the angled pill + 3 ascending dots with
/// staggered `35ms` [SpringSimulation] entrance and a `2.2s` Studio Crimson
/// breathing pulse on the 3rd dot when [isLive] is `true`.
class OdotLogoMark extends StatefulWidget {
  const OdotLogoMark({
    super.key,
    this.size = 24,
    this.isLive = false,
    this.monochrome = false,
    this.monochromeColor,
  });

  final double size;
  final bool isLive;
  final bool monochrome;
  final Color? monochromeColor;

  @override
  State<OdotLogoMark> createState() => _OdotLogoMarkState();
}

class _OdotLogoMarkState extends State<OdotLogoMark>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _pulseController;
  late final SpringSimulation _spring;

  static const double _staggerStepSeconds = 0.035;
  static const double _entranceTotalSeconds = 0.72;

  @override
  void initState() {
    super.initState();
    _spring = SpringSimulation(kOdotSpringDescription, 0.0, 1.0, 0.0);
    _entranceController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (_entranceTotalSeconds * 1000).round()),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _entranceController.value = 1.0;
      _pulseController.stop();
      _pulseController.value = 0.5;
    } else {
      if (_entranceController.status == AnimationStatus.dismissed) {
        _entranceController.forward();
      }
      _syncPulseAnimation(reduceMotion: false);
    }
  }

  @override
  void didUpdateWidget(OdotLogoMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLive != widget.isLive) {
      _syncPulseAnimation(
        reduceMotion: MediaQuery.disableAnimationsOf(context),
      );
    }
  }

  void _syncPulseAnimation({required bool reduceMotion}) {
    if (widget.isLive && !reduceMotion) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      _pulseController.stop();
      _pulseController.value = widget.isLive ? 1.0 : 0.0;
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  double _springProgressFor(int index, double elapsedSeconds) {
    if (MediaQuery.disableAnimationsOf(context)) return 1.0;
    final localT = elapsedSeconds - (index * _staggerStepSeconds);
    if (localT <= 0.0) return 0.0;
    if (_entranceController.isCompleted) return 1.0;
    return _spring.x(localT).clamp(0.0, 1.18);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_entranceController, _pulseController]),
        builder: (context, _) {
          final elapsedSec =
              _entranceController.value * _entranceTotalSeconds;
          final pulseSine = reduceMotion
              ? (widget.isLive ? 1.0 : 0.0)
              : 0.5 - 0.5 * math.cos(_pulseController.value * math.pi);

          return CustomPaint(
            painter: _OdotLogoMarkPainter(
              isLive: widget.isLive,
              monochrome: widget.monochrome,
              monochromeColor: widget.monochromeColor ?? Colors.white,
              pillScale: _springProgressFor(0, elapsedSec),
              dot1Scale: _springProgressFor(1, elapsedSec),
              dot2Scale: _springProgressFor(2, elapsedSec),
              dot3Scale: _springProgressFor(3, elapsedSec),
              livePulse: pulseSine,
            ),
          );
        },
      ),
    );
  }
}

class _OdotLogoMarkPainter extends CustomPainter {
  const _OdotLogoMarkPainter({
    required this.isLive,
    required this.monochrome,
    required this.monochromeColor,
    required this.pillScale,
    required this.dot1Scale,
    required this.dot2Scale,
    required this.dot3Scale,
    required this.livePulse,
  });

  final bool isLive;
  final bool monochrome;
  final Color monochromeColor;
  final double pillScale;
  final double dot1Scale;
  final double dot2Scale;
  final double dot3Scale;
  final double livePulse;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    final basePaint = Paint()..style = PaintingStyle.fill;
    if (monochrome) {
      basePaint.color = monochromeColor;
    } else {
      basePaint.shader = const LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: [
          OdotGlassPalette.royalPurple,
          OdotGlassPalette.electricViolet,
          OdotGlassPalette.orchidMagenta,
        ],
      ).createShader(rect);
    }

    // 1. Angled pill at bottom-left (-42 degrees perpendicular to ascending dots)
    if (pillScale > 0.01) {
      final pillCenter = Offset(w * 0.24, h * 0.66);
      final pillWidth = w * 0.14 * pillScale;
      final pillHeight = h * 0.34 * pillScale;
      canvas.save();
      canvas.translate(pillCenter.dx, pillCenter.dy);
      canvas.rotate(-math.pi / 4.3);
      final pillRRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: pillWidth,
          height: pillHeight,
        ),
        Radius.circular(pillWidth / 2),
      );
      canvas.drawRRect(pillRRect, basePaint);
      canvas.restore();
    }

    // 2. Ascending dots along 45-degree trajectory
    if (dot1Scale > 0.01) {
      canvas.drawCircle(
        Offset(w * 0.44, h * 0.54),
        w * 0.055 * dot1Scale,
        basePaint,
      );
    }
    if (dot2Scale > 0.01) {
      canvas.drawCircle(
        Offset(w * 0.60, h * 0.41),
        w * 0.074 * dot2Scale,
        basePaint,
      );
    }

    // 3. Third ascending dot — animates to Studio Crimson (#E12222) when Live
    if (dot3Scale > 0.01) {
      final dot3Center = Offset(w * 0.79, h * 0.26);
      final dot3Radius = w * 0.102 * dot3Scale;

      if (isLive) {
        final glowPaint = Paint()
          ..color = OdotGlassPalette.studioCrimson
              .withValues(alpha: 0.28 + 0.34 * livePulse)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            w * (0.09 + 0.06 * livePulse),
          );
        canvas.drawCircle(
          dot3Center,
          dot3Radius * (1.25 + 0.22 * livePulse),
          glowPaint,
        );

        final crimsonPaint = Paint()
          ..color = OdotGlassPalette.studioCrimson
          ..style = PaintingStyle.fill;
        canvas.drawCircle(dot3Center, dot3Radius, crimsonPaint);
      } else {
        canvas.drawCircle(dot3Center, dot3Radius, basePaint);
      }
    }
  }

  @override
  bool shouldRepaint(_OdotLogoMarkPainter oldDelegate) {
    return oldDelegate.isLive != isLive ||
        oldDelegate.monochrome != monochrome ||
        oldDelegate.monochromeColor != monochromeColor ||
        oldDelegate.pillScale != pillScale ||
        oldDelegate.dot1Scale != dot1Scale ||
        oldDelegate.dot2Scale != dot2Scale ||
        oldDelegate.dot3Scale != dot3Scale ||
        oldDelegate.livePulse != livePulse;
  }
}
