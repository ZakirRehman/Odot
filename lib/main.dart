import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/data/repositories/web_note_repository.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge rendering so AuroraBackdrop flows behind system bars.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final capabilities = await DeviceCapabilities.detect();
  final launchedViaDeepLink =
      await MethodChannelVoiceBridgeService.peekHasPendingDeepLink();

  if (kIsWeb) {
    final repository = WebNoteRepository();
    await repository.initialize();
    final prefs = await repository.getPreferences();
    if (launchedViaDeepLink && !prefs.hasSeenSplash) {
      unawaited(repository.updateHasSeenSplash(true));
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
        child: const OdotApp(),
      ),
    );
    return;
  }

  final database = AppDatabase();
  final repository = NoteRepository(database);
  await repository.initialize();
  final prefs = await repository.getPreferences();
  if (launchedViaDeepLink && !prefs.hasSeenSplash) {
    unawaited(repository.updateHasSeenSplash(true));
  }

  runApp(
    ProviderScope(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(capabilities),
        hasSeenSplashOverrideProvider
            .overrideWithValue(prefs.hasSeenSplash || launchedViaDeepLink),
        deepLinkBypassSplashProvider.overrideWithValue(launchedViaDeepLink),
        appDatabaseProvider.overrideWith((ref) {
          ref.onDispose(database.close);
          return database;
        }),
      ],
      child: const OdotApp(),
    ),
  );
}
