import 'dart:async';

import 'package:flutter/material.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/presentation/widgets/odot_logo_mark.dart';

/// Crisp 600ms first-launch splash displaying ODOT's spring-animated brand mark
/// on Obsidian Navy (`#0E1324`). Never shown on subsequent launches or deep links.
class OdotSplashScreen extends StatefulWidget {
  const OdotSplashScreen({
    super.key,
    required this.onMounted,
    required this.onFinished,
  });

  static const Duration firstLaunchDuration = Duration(milliseconds: 600);

  final VoidCallback onMounted;
  final VoidCallback onFinished;

  @override
  State<OdotSplashScreen> createState() => _OdotSplashScreenState();
}

class _OdotSplashScreenState extends State<OdotSplashScreen> {
  Timer? _finishTimer;

  @override
  void initState() {
    super.initState();
    widget.onMounted();
    _finishTimer = Timer(OdotSplashScreen.firstLaunchDuration, () {
      if (mounted) {
        widget.onFinished();
      }
    });
  }

  @override
  void dispose() {
    _finishTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('odot_splash_screen'),
      backgroundColor: OdotGlassPalette.obsidianNavy,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const OdotLogoMark(size: 56),
            const SizedBox(height: 14),
            Text(
              'odot',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.94),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
