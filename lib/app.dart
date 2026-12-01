import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/screens/odot_screen.dart';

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
            systemNavigationBarColor: Colors.transparent,
          )
        : SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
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
        home: const OdotMainScreen(),
      ),
    );
  }
}
