import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

void main() {
  late AppDatabase db;
  late StubLockScreenService lockService;
  late StubHomeWidgetService widgetService;

  Widget buildTestApp({
    DeviceCapabilities capabilities = const DeviceCapabilities.modern(),
  }) {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    lockService = StubLockScreenService(capabilities: capabilities);
    widgetService = StubHomeWidgetService();

    return ProviderScope(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(capabilities),
        appDatabaseProvider.overrideWithValue(db),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
        hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        hasSeenSplashOverrideProvider.overrideWithValue(true),
      ],
      child: const OdotApp(),
    );
  }

  Future<void> disposeTestApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(db.close);
  }

  testWidgets(
      '3-state flow: Edit -> Done -> Go Live -> Tap to Edit -> Archive & Restore',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    // State 1: Empty / Edit Mode
    expect(find.text('Start typing...'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.bySemanticsLabel('0 of 280 characters'), findsOneWidget);

    // Empty-note guard: tapping Done while empty keeps Edit Mode
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Go Live'), findsNothing);

    // Enter note text and tap Done -> transitions to Action Mode
    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Pick up parcel after lunch',
    );
    await tester.pump();
    expect(find.bySemanticsLabel('26 of 280 characters'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('archive_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('go_live_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('trash_button')), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);

    // Toggle Go Live -> ● Live
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Live'), findsOneWidget);
    expect(find.text('Pinned to lock screen'), findsOneWidget);
    expect(lockService.currentLiveNote?.content, 'Pick up parcel after lunch');
    expect(widgetService.lastSyncedNote?.isLive, isTrue);

    // Tap committed card -> re-enters Edit Mode
    await tester.tap(find.byKey(const ValueKey('committed_note_tap_target')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('note_text_field')), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    // Tap Done -> back to Action Mode, then Archive note
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey('archive_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    // Card resets to empty Edit Mode and Live session ends
    expect(find.text('Start typing...'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(lockService.currentLiveNote, isNull);

    // Open '...' Menu Sheet, verify archived note, and Restore it
    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();

    expect(find.text('odot • Crafted by AllDotStudios'), findsOneWidget);
    expect(find.text('Pick up parcel after lunch'), findsOneWidget);

    final restoreFinder = find.bySemanticsLabel('Restore note to active card');
    await tester.ensureVisible(restoreFinder);
    await tester.pumpAndSettle();
    await tester.tap(restoreFinder);
    await tester.pumpAndSettle();

    // Restored note is back on main card in Action Mode
    expect(find.text('Pick up parcel after lunch'), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);

    await disposeTestApp(tester);
  });

  testWidgets('Trash moves note to soft-delete and resets active card',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Temporary reminder',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trash_button')));
    await tester.pumpAndSettle();

    expect(find.text('Start typing...'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    final repo = NoteRepository(db);
    final history = await tester.runAsync(
      () => repo.watchHistoryNotes(1, includeDeleted: true).first,
    );
    expect(history, hasLength(1));
    expect(history!.first.content, 'Temporary reminder');

    await disposeTestApp(tester);
  });

  testWidgets('Theme switcher updates OdotThemeExtension inside menu sheet',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Frost'));
    await tester.pumpAndSettle();

    final context = tester.element(find.byKey(const ValueKey('menu_button')));
    expect(context.mounted, isTrue);
    final theme = Theme.of(context).extension<OdotThemeExtension>();
    expect(theme?.preset, OdotThemePreset.studioFrost);
    expect(theme?.brightness, Brightness.light);

    await disposeTestApp(tester);
  });

  testWidgets(
      'OdotGlassSurface uses BackdropFilter on modern devices and disables it on legacy devices',
      (tester) async {
    final obsidian = OdotThemeExtension.studioObsidian();

    // Modern device -> BackdropFilter enabled, nested glass skips second filter
    await tester.pumpWidget(
      MaterialApp(
        home: OdotGlassSurface(
          borderRadius: BorderRadius.circular(24),
          capabilities: const DeviceCapabilities.modern(),
          gradientColors: [
            obsidian.cardGradientTopLeft,
            obsidian.cardGradientBottomRight,
          ],
          borderColors: [
            obsidian.cardBorderTopLeft,
            obsidian.cardBorderBottomRight,
          ],
          child: OdotGlassSurface(
            borderRadius: BorderRadius.circular(12),
            capabilities: const DeviceCapabilities.modern(),
            gradientColors: [
              obsidian.buttonFrostTopLeft,
              obsidian.buttonFrostBottomRight,
            ],
            borderColors: [
              obsidian.buttonBorderTopLeft,
              obsidian.buttonBorderBottomRight,
            ],
            child: const Text('Nested'),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);

    // Legacy device -> zero BackdropFilter layers
    await tester.pumpWidget(
      MaterialApp(
        home: OdotGlassSurface(
          borderRadius: BorderRadius.circular(24),
          capabilities: const DeviceCapabilities.legacy(),
          gradientColors: [
            obsidian.cardGradientTopLeft,
            obsidian.cardGradientBottomRight,
          ],
          borderColors: [
            obsidian.cardBorderTopLeft,
            obsidian.cardBorderBottomRight,
          ],
          child: const Text('Legacy'),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(OdotGlassPalette.studioCrimson, const Color(0xFFE12222));
  });

  testWidgets('Whitespace-only note cannot be committed via Done', (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      '   \n\t  ',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    expect(find.text('Done'), findsOneWidget);
    expect(find.byKey(const ValueKey('go_live_button')), findsNothing);
    final active = await tester.runAsync(() => NoteRepository(db).getActiveNote(1));
    expect(active, isNull);

    await disposeTestApp(tester);
  });

  testWidgets('Tapping committed card places cursor at end of text',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    const noteText = 'Buy coffee beans';
    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      noteText,
    );
    final fieldBefore =
        tester.widget<TextField>(find.byKey(const ValueKey('note_text_field')));
    fieldBefore.controller!.selection = const TextSelection.collapsed(offset: 0);

    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('committed_note_tap_target')));
    await tester.pumpAndSettle();

    final fieldAfter =
        tester.widget<TextField>(find.byKey(const ValueKey('note_text_field')));
    expect(
      fieldAfter.controller!.selection,
      const TextSelection.collapsed(offset: noteText.length),
    );

    await disposeTestApp(tester);
  });

  testWidgets(
      'Renders without overflow on iPhone SE with keyboard open and long profile name',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    lockService =
        StubLockScreenService(capabilities: const DeviceCapabilities.legacy());
    widgetService = StubHomeWidgetService();

    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.createProfile('Personal & Work Reminders');
    });

    // Simulate iPhone SE viewport (375x667) with keyboard inset & safe area.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(375, 667),
          padding: EdgeInsets.only(top: 20, bottom: 0),
          viewInsets: EdgeInsets.only(bottom: 290),
        ),
        child: ProviderScope(
          overrides: [
            deviceCapabilitiesProvider
                .overrideWithValue(const DeviceCapabilities.legacy()),
            appDatabaseProvider.overrideWithValue(db),
            lockScreenServiceProvider.overrideWithValue(lockService),
            homeWidgetServiceProvider.overrideWithValue(widgetService),
            hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
          ],
          child: const OdotApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Personal & Work Reminders'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await disposeTestApp(tester);
  });

  testWidgets('Unmounting mid-archive dismiss animation does not throw',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Dispose safety check',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('archive_button')));
    await tester.pump(const Duration(milliseconds: 50));

    // Unmount before the 220ms dismiss delay completes.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);

    await tester.runAsync(db.close);
  });

  testWidgets('Rapid Go Live UI taps never corrupt Live state', (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Serialized toggle check',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Live'), findsOneWidget);
    expect(lockService.currentLiveNote?.isLive, isTrue);

    await disposeTestApp(tester);
  });

  testWidgets('Switching to empty profile clears card into Edit Mode cleanly',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Personal active note',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();
    expect(find.text('Go Live'), findsOneWidget);

    // Open menu and create a new Work profile.
    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ New'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new_profile_name_field')),
      'Work',
    );
    await tester.tap(find.byKey(const ValueKey('submit_new_profile_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    // Dismiss sheet.
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();

    // Work profile has no active note -> Edit Mode without leaking Personal note.
    expect(find.text('Personal active note'), findsNothing);
    expect(find.text('Start typing...'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await disposeTestApp(tester);
  });

  testWidgets('App lifecycle pause flushes pending debounced draft',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Draft before background',
    );
    // Do NOT wait 220ms debounce; immediately send app through backgrounding.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();

    final active = await tester.runAsync(() => NoteRepository(db).getActiveNote(1));
    expect(active?.content, 'Draft before background');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await disposeTestApp(tester);
  });

  testWidgets(
      'Go Live permission denied reverts live state and shows glass toast with Settings action',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Pin reminder',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    lockService.nextOutcome = const LiveSurfaceOutcome(
      status: LiveSurfaceStatus.permissionDenied,
      message: 'Enable notifications in Settings to pin Live notes.',
    );

    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pumpAndSettle();

    expect(find.text('Go Live'), findsOneWidget);
    expect(find.text('Live'), findsNothing);
    expect(
      find.text('Enable notifications in Settings to pin Live notes.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('toast_action_button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toast_action_button')));
    await tester.pumpAndSettle();
    expect(lockService.openedSettings, isTrue);

    await disposeTestApp(tester);
  });

  testWidgets('Stop Live notification action clears Live state cleanly',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'Active live note',
    );
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Live'), findsOneWidget);

    lockService.simulateStopLiveFromNotification();
    await tester.pumpAndSettle();

    expect(find.text('Go Live'), findsOneWidget);
    expect(lockService.currentLiveNote, isNull);
    expect(widgetService.lastSyncedNote?.isLive, isFalse);

    await disposeTestApp(tester);
  });
}
