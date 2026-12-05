import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/data/repositories/web_note_repository.dart';
import 'package:odot/domain/models/profile_model.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

const AppPreferencesModel _fallbackPreferences = AppPreferencesModel(
  activeProfileId: 1,
  fontStyle: OdotFontStyle.sans,
);

final ValueNotifier<String?> _unhandledDartError = ValueNotifier<String?>(null);

void _reportVisibleDartError(Object error, StackTrace stack) {
  final formatted = '$error\n\n$stack';
  debugPrint('ODOT Unhandled PlatformDispatcher error: $formatted');
  if (_unhandledDartError.value == formatted) return;
  if (WidgetsBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _unhandledDartError.value = formatted;
    });
  } else {
    _unhandledDartError.value = formatted;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  ErrorWidget.builder = (FlutterErrorDetails details) {
    final stack = details.stack;
    final message = stack == null
        ? details.exceptionAsString()
        : '${details.exceptionAsString()}\n\n$stack';
    return _OdotDartErrorView(
      title: 'ODOT Widget Error',
      errorText: message,
    );
  };

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('ODOT FlutterError: ${details.exceptionAsString()}');
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    _reportVisibleDartError(error, stack);
    return true;
  };

  try {
    // Edge-to-edge rendering so AuroraBackdrop flows behind system bars.
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (error, stack) {
      debugPrint(
        'ODOT SystemChrome.setEnabledSystemUIMode failed: $error\n$stack',
      );
    }

    DeviceCapabilities capabilities = const DeviceCapabilities.modern();
    try {
      capabilities = await DeviceCapabilities.detect();
    } catch (error, stack) {
      debugPrint('ODOT DeviceCapabilities.detect failed: $error\n$stack');
    }

    bool launchedViaDeepLink = false;
    try {
      launchedViaDeepLink =
          await MethodChannelVoiceBridgeService.peekHasPendingDeepLink();
    } catch (error, stack) {
      debugPrint('ODOT peekHasPendingDeepLink failed: $error\n$stack');
    }

    if (kIsWeb) {
      final repository = WebNoteRepository();
      var prefs = _fallbackPreferences;
      try {
        await repository.initialize();
        prefs = await repository.getPreferences();
        if (launchedViaDeepLink && !prefs.hasSeenSplash) {
          unawaited(
            repository.updateHasSeenSplash(true).catchError((
              Object e,
              StackTrace st,
            ) {
              debugPrint('ODOT updateHasSeenSplash failed: $e\n$st');
            }),
          );
        }
      } catch (error, stack) {
        debugPrint('ODOT Web repository startup failed: $error\n$stack');
      }

      runApp(
        ProviderScope(
          overrides: [
            deviceCapabilitiesProvider.overrideWithValue(capabilities),
            hasSeenSplashOverrideProvider
                .overrideWithValue(prefs.hasSeenSplash || launchedViaDeepLink),
            deepLinkBypassSplashProvider.overrideWithValue(launchedViaDeepLink),
            noteRepositoryProvider.overrideWith((ref) {
              ref.onDispose(repository.dispose);
              return repository;
            }),
          ],
          child: const _OdotErrorBoundaryHost(child: OdotApp()),
        ),
      );
      return;
    }

    AppDatabase? database;
    var prefs = _fallbackPreferences;
    var dbReady = false;
    try {
      database = AppDatabase();
      final repository = NoteRepository(database);
      await repository.initialize();
      prefs = await repository.getPreferences();
      dbReady = true;
      if (launchedViaDeepLink && !prefs.hasSeenSplash) {
        unawaited(
          repository.updateHasSeenSplash(true).catchError((
            Object e,
            StackTrace st,
          ) {
            debugPrint('ODOT updateHasSeenSplash failed: $e\n$st');
          }),
        );
      }
    } catch (error, stack) {
      debugPrint(
        'ODOT database startup failed; using fallback repository: $error\n$stack',
      );
      try {
        await database?.close();
      } catch (closeError, closeStack) {
        debugPrint(
          'ODOT failed closing partial database: $closeError\n$closeStack',
        );
      }
      database = null;
    }

    final activeDatabase = database;
    final fallbackRepository = dbReady ? null : WebNoteRepository();

    runApp(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider.overrideWithValue(capabilities),
          hasSeenSplashOverrideProvider
              .overrideWithValue(prefs.hasSeenSplash || launchedViaDeepLink),
          deepLinkBypassSplashProvider.overrideWithValue(launchedViaDeepLink),
          if (dbReady && activeDatabase != null)
            appDatabaseProvider.overrideWith((ref) {
              ref.onDispose(activeDatabase.close);
              return activeDatabase;
            })
          else if (fallbackRepository != null)
            noteRepositoryProvider.overrideWith((ref) {
              ref.onDispose(fallbackRepository.dispose);
              return fallbackRepository;
            }),
        ],
        child: const _OdotErrorBoundaryHost(child: OdotApp()),
      ),
    );
  } catch (error, stack) {
    debugPrint('ODOT fatal startup error: $error\n$stack');
    runApp(
      _OdotDartErrorView(
        title: 'ODOT Startup Error',
        errorText: '$error\n\n$stack',
      ),
    );
  }
}

class _OdotErrorBoundaryHost extends StatelessWidget {
  const _OdotErrorBoundaryHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: _unhandledDartError,
      builder: (context, errorText, _) {
        if (errorText != null) {
          return _OdotDartErrorView(
            title: 'ODOT Runtime Error',
            errorText: errorText,
            onDismiss: () => _unhandledDartError.value = null,
          );
        }
        return child;
      },
    );
  }
}

class _OdotDartErrorView extends StatefulWidget {
  const _OdotDartErrorView({
    required this.title,
    required this.errorText,
    this.onDismiss,
  });

  final String title;
  final String errorText;
  final VoidCallback? onDismiss;

  @override
  State<_OdotDartErrorView> createState() => _OdotDartErrorViewState();
}

class _OdotDartErrorViewState extends State<_OdotDartErrorView> {
  bool _copied = false;

  Future<void> _copyError() async {
    await Clipboard.setData(ClipboardData(text: widget.errorText));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFF0E1324),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    GestureDetector(
                      onTap: _copyError,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _copied ? 'Copied' : 'Copy Error Log',
                          style: const TextStyle(
                            color: Color(0xFF0E1324),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                    if (widget.onDismiss != null) ...[
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: widget.onDismiss,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF334155),
                            ),
                          ),
                          child: const Text(
                            'Dismiss',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161D35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF2A3556)),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        widget.errorText,
                        style: const TextStyle(
                          color: Color(0xFFE2E8F0),
                          fontSize: 12,
                          height: 1.35,
                          fontFamily: 'monospace',
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
