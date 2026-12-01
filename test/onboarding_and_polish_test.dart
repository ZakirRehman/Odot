import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/haptics/odot_haptics.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/platform_bridges/backup_bridge_service.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/screens/odot_screen.dart';
import 'package:odot/presentation/widgets/odot_logo_mark.dart';

void main() {
  late AppDatabase db;
  late StubVoiceBridgeService voiceBridge;
  late StubBackupBridgeService backupBridge;
  late StubLockScreenService lockService;
  late StubHomeWidgetService widgetService;

  Widget buildApp({bool disableAnimations = false}) {
    const caps = DeviceCapabilities.modern();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    voiceBridge = StubVoiceBridgeService();
    backupBridge = StubBackupBridgeService();
    lockService = StubLockScreenService(capabilities: caps);
    widgetService = StubHomeWidgetService();

    Widget child = const OdotApp();
    if (disableAnimations) {
      child = MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: child,
      );
    }

    return ProviderScope(
      overrides: [
        deviceCapabilitiesProvider
            .overrideWithValue(const DeviceCapabilities.modern()),
        appDatabaseProvider.overrideWithValue(db),
        voiceBridgeServiceProvider.overrideWithValue(voiceBridge),
        backupBridgeServiceProvider.overrideWithValue(backupBridge),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
      ],
      child: child,
    );
  }

  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(db.close);
  }

  testWidgets(
      'First launch displays 3-card OnboardingGlassTour and Replay re-opens it',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('onboarding_glass_tour')), findsOneWidget);
    expect(find.text('Single-Canvas Focus'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Pin to Lock Screen (● Live)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('Start Writing'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('onboarding_glass_tour')), findsNothing);
    final prefsAfterTour =
        await tester.runAsync(() => NoteRepository(db).exportSnapshot());
    expect(prefsAfterTour?.preferences.hasCompletedOnboarding, isTrue);

    // Open menu sheet and replay Welcome Tour.
    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();

    final replayFinder = find.byKey(const ValueKey('replay_onboarding_button'));
    await tester.ensureVisible(replayFinder);
    await tester.pumpAndSettle();
    await tester.tap(replayFinder);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('onboarding_glass_tour')), findsOneWidget);

    // Skip dismisses and persists completion again.
    await tester.tap(find.byKey(const ValueKey('onboarding_skip_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('onboarding_glass_tour')), findsNothing);

    await disposeApp(tester);
  });

  testWidgets(
      'Menu sheet supports Haptics toggle, Quick Settings tile pin, and Backup export/restore',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(
            db = AppDatabase.forTesting(NativeDatabase.memory()),
          ),
          voiceBridgeServiceProvider.overrideWithValue(
            voiceBridge = StubVoiceBridgeService()..canPinTile = true,
          ),
          backupBridgeServiceProvider.overrideWithValue(
            backupBridge = StubBackupBridgeService(),
          ),
          lockScreenServiceProvider.overrideWithValue(
            lockService = StubLockScreenService(
              capabilities: const DeviceCapabilities.modern(),
            ),
          ),
          homeWidgetServiceProvider.overrideWithValue(
            widgetService = StubHomeWidgetService(),
          ),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
          hasSeenSplashOverrideProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Commit a note first so export contains real user data.
    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Original note',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();

    // Toggle Haptics off cleanly.
    final hapticsToggle = find.byKey(const ValueKey('haptics_enabled_toggle'));
    await tester.ensureVisible(hapticsToggle);
    await tester.pumpAndSettle();
    await tester.tap(hapticsToggle);
    await tester.pumpAndSettle();

    final snap = await tester.runAsync(() => NoteRepository(db).exportSnapshot());
    expect(snap?.preferences.hapticsEnabled, isFalse);

    // Android 13+ Quick Settings tile pin row appears when supported.
    final pinTileButton = find.byKey(const ValueKey('pin_qs_tile_button'));
    expect(pinTileButton, findsOneWidget);
    await tester.ensureVisible(pinTileButton);
    await tester.pumpAndSettle();
    await tester.tap(pinTileButton);
    await tester.pumpAndSettle();
    expect(voiceBridge.tilePinRequested, isTrue);

    // Export .odot backup and stage it for restore preview confirmation.
    final exportButton = find.byKey(const ValueKey('export_backup_button'));
    await tester.ensureVisible(exportButton);
    await tester.pumpAndSettle();
    await tester.tap(exportButton);
    await tester.pumpAndSettle();

    expect(backupBridge.lastSharedFileName, startsWith('odot_backup_'));
    expect(backupBridge.lastSharedFileName, endsWith('.odot'));
    expect(backupBridge.lastSharedJson, contains('Original note'));

    // Replace active note before restoring the exported snapshot.
    backupBridge.nextPickedJson = backupBridge.lastSharedJson;
    await tester.runAsync(() => NoteRepository(db).upsertActiveNote(1, 'Edited'));

    final restoreButton = find.byKey(const ValueKey('restore_backup_button'));
    await tester.ensureVisible(restoreButton);
    await tester.pumpAndSettle();
    await tester.tap(restoreButton);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('restore_preview_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm_restore_backup_button')));
    await tester.pumpAndSettle();

    final restoredActive =
        await tester.runAsync(() => NoteRepository(db).getActiveNote(1));
    expect(restoredActive?.content, 'Original note');

    await disposeApp(tester);
  });

  testWidgets('OdotLogoMark respects disableAnimations for reduce-motion users',
      (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: OdotLogoMark(size: 44, isLive: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OdotLogoMark), findsOneWidget);
  });

  test('OdotHaptics gates HapticFeedback calls by enabled & isMounted',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call);
      }
      return null;
    });

    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    const disabled = OdotHaptics(enabled: false);
    await disabled.onDoneCommit();
    await disabled.onGoLiveActivated(isLive: true);
    await disabled.onVoiceCommit();
    await disabled.onProfileSwitch();
    await disabled.onCardTap();
    expect(calls, isEmpty);

    const active = OdotHaptics(enabled: true);
    await active.onDoneCommit(isMounted: () => false);
    expect(calls.length, 1);

    calls.clear();
    await active.onGoLiveActivated(isLive: true, isMounted: () => true);
    expect(calls.length, 2);
  });

  testWidgets(
      'First launch shows <= 700ms splash, persists hasSeenSplash = true, and enters OdotMainScreen',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(
            db = AppDatabase.forTesting(NativeDatabase.memory()),
          ),
          voiceBridgeServiceProvider.overrideWithValue(
            voiceBridge = StubVoiceBridgeService(),
          ),
          backupBridgeServiceProvider.overrideWithValue(
            backupBridge = StubBackupBridgeService(),
          ),
          lockScreenServiceProvider.overrideWithValue(
            lockService = StubLockScreenService(
              capabilities: const DeviceCapabilities.modern(),
            ),
          ),
          homeWidgetServiceProvider.overrideWithValue(
            widgetService = StubHomeWidgetService(),
          ),
          hasSeenSplashOverrideProvider.overrideWithValue(false),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('odot_splash_screen')), findsOneWidget);
    expect(find.byType(OdotMainScreen), findsNothing);

    // Persisted immediately on splash mount so subsequent boots skip splash.
    final persistedOnMount =
        await tester.runAsync(() => NoteRepository(db).getPreferences());
    expect(persistedOnMount?.hasSeenSplash, isTrue);

    // Advances past 600ms splash + 180ms cross-fade cleanly.
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('odot_splash_screen')), findsNothing);
    expect(find.byType(OdotMainScreen), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets(
      'Subsequent launch (hasSeenSplash == true) skips splash and mounts OdotMainScreen immediately',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.updateHasSeenSplash(true);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(db),
          voiceBridgeServiceProvider.overrideWithValue(
            voiceBridge = StubVoiceBridgeService(),
          ),
          backupBridgeServiceProvider.overrideWithValue(
            backupBridge = StubBackupBridgeService(),
          ),
          lockScreenServiceProvider.overrideWithValue(
            lockService = StubLockScreenService(
              capabilities: const DeviceCapabilities.modern(),
            ),
          ),
          homeWidgetServiceProvider.overrideWithValue(
            widgetService = StubHomeWidgetService(),
          ),
          hasSeenSplashOverrideProvider.overrideWithValue(true),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    // Single frame only (Duration.zero): no splash screen, no timer delay.
    await tester.pump();

    expect(find.byKey(const ValueKey('odot_splash_screen')), findsNothing);
    expect(find.byType(OdotMainScreen), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets(
      'Deep-link launch bypasses splash even on first open and persists hasSeenSplash = true',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(
            db = AppDatabase.forTesting(NativeDatabase.memory()),
          ),
          voiceBridgeServiceProvider.overrideWithValue(
            voiceBridge = StubVoiceBridgeService(),
          ),
          backupBridgeServiceProvider.overrideWithValue(
            backupBridge = StubBackupBridgeService(),
          ),
          lockScreenServiceProvider.overrideWithValue(
            lockService = StubLockScreenService(
              capabilities: const DeviceCapabilities.modern(),
            ),
          ),
          homeWidgetServiceProvider.overrideWithValue(
            widgetService = StubHomeWidgetService(),
          ),
          hasSeenSplashOverrideProvider.overrideWithValue(false),
          deepLinkBypassSplashProvider.overrideWithValue(true),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('odot_splash_screen')), findsNothing);
    expect(find.byType(OdotMainScreen), findsOneWidget);

    await tester.pumpAndSettle();
    final prefs =
        await tester.runAsync(() => NoteRepository(db).getPreferences());
    expect(prefs?.hasSeenSplash, isTrue);

    await disposeApp(tester);
  });
}
