import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/presentation/providers/note_providers.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/screens/odot_screen.dart';
import 'package:odot/presentation/screens/splash_screen.dart';

/// Root Material application configured with ODOT's dynamic glass ThemeExtension.
class OdotApp extends ConsumerWidget {
  const OdotApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassTheme = ref.watch(odotThemeExtensionProvider);
    final fontStyle = ref.watch(fontStyleProvider);
    final isLight = glassTheme.brightness == Brightness.light;

    final overlayStyle = isLight
        ? SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          )
        : SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.light,
            systemNavigationBarContrastEnforced: false,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
        title: 'ODOT',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: glassTheme.brightness,
          fontFamily: fontStyle.fontFamily,
          scaffoldBackgroundColor: glassTheme.canvasTop,
          splashFactory: NoSplash.splashFactory,
          extensions: [glassTheme],
        ),
        home: const _OdotStartupGate(),
      ),
    );
  }
}

/// Routes first-time launches through a crisp 600ms splash, while bypassing
/// splash immediately (`Duration.zero`) for returning users and deep links.
class _OdotStartupGate extends ConsumerStatefulWidget {
  const _OdotStartupGate();

  @override
  ConsumerState<_OdotStartupGate> createState() => _OdotStartupGateState();
}

class _OdotStartupGateState extends ConsumerState<_OdotStartupGate> {
  bool _resolved = false;
  bool _showingSplash = false;
  bool _persistedSplashFlag = false;

  void _resolveStartupIfReady(bool? hasSeenSplash, bool bypassDeepLink) {
    if (_resolved) return;

    if (bypassDeepLink) {
      _resolved = true;
      _showingSplash = false;
      if (hasSeenSplash != true) {
        _persistSplashSeenSoon();
      }
      return;
    }

    if (hasSeenSplash == null) {
      return;
    }

    _resolved = true;
    _showingSplash = !hasSeenSplash;
  }

  void _persistSplashSeenSoon() {
    if (_persistedSplashFlag) return;
    _persistedSplashFlag = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(noteActionsProvider).setHasSeenSplash(true));
    });
  }

  void _handleSplashMounted() {
    if (_persistedSplashFlag) return;
    _persistedSplashFlag = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(noteActionsProvider).setHasSeenSplash(true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final bypassDeepLink = ref.watch(deepLinkBypassSplashProvider);
    final hasSeenSplash = ref.watch(hasSeenSplashAsyncProvider);
    _resolveStartupIfReady(hasSeenSplash, bypassDeepLink);

    if (!_resolved) {
      return const ColoredBox(
        key: ValueKey('odot_startup_loading'),
        color: OdotGlassPalette.obsidianNavy,
      );
    }

    // Subsequent launches and deep-link cold starts render OdotMainScreen directly
    // on frame 0 with zero splash widget or timer overhead.
    if (!_showingSplash) {
      return const OdotMainScreen();
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeOut,
      child: _showingSplash
          ? OdotSplashScreen(
              onMounted: _handleSplashMounted,
              onFinished: () {
                if (mounted) {
                  setState(() => _showingSplash = false);
                }
              },
            )
          : const OdotMainScreen(),
    );
  }
}
