import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

void main() {
  late AppDatabase db;
  late StubLockScreenService lockService;
  late StubHomeWidgetService widgetService;

  Widget buildApp(AppDatabase database) {
    lockService = StubLockScreenService(
      capabilities: const DeviceCapabilities.modern(),
    );
    widgetService = StubHomeWidgetService();

    return ProviderScope(
      overrides: [
        deviceCapabilitiesProvider
            .overrideWithValue(const DeviceCapabilities.modern()),
        appDatabaseProvider.overrideWithValue(database),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
        hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        hasSeenSplashOverrideProvider.overrideWithValue(true),
      ],
      child: const OdotApp(),
    );
  }

  Future<void> disposeApp(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(database.close);
  }

  test(
      '1. Drift schema migration from v4 single noteText to v5 TodoItems and showCheckboxes',
      () async {
    final executor = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('''
          CREATE TABLE profiles (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            theme_id TEXT NOT NULL DEFAULT 'studio_obsidian',
            created_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP))
          );
        ''');
        rawDb.execute('''
          CREATE TABLE notes (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
            content TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'active',
            is_live INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP)),
            updated_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP))
          );
        ''');
        rawDb.execute('''
          CREATE TABLE app_preferences (
            id INTEGER NOT NULL PRIMARY KEY,
            active_profile_id INTEGER NOT NULL DEFAULT 1,
            font_style TEXT NOT NULL DEFAULT 'sans',
            wallpaper_path TEXT NULL,
            quick_start_keyboard INTEGER NOT NULL DEFAULT 1,
            auto_go_live_on_voice INTEGER NOT NULL DEFAULT 0,
            has_completed_onboarding INTEGER NOT NULL DEFAULT 0,
            has_seen_splash INTEGER NOT NULL DEFAULT 0,
            haptics_enabled INTEGER NOT NULL DEFAULT 1
          );
        ''');
        rawDb.execute(
          "INSERT INTO profiles (id, name, theme_id) VALUES (1, 'Personal', 'studio_obsidian');",
        );
        rawDb.execute(
          "INSERT INTO app_preferences (id, active_profile_id, font_style) VALUES (1, 1, 'sans');",
        );
        rawDb.execute(
          "INSERT INTO notes (id, profile_id, content, status, is_live) VALUES (10, 1, 'Buy coffee\nCall Alex\nShip build', 'active', 0);",
        );
        rawDb.execute(
          "INSERT INTO notes (id, profile_id, content, status, is_live) VALUES (11, 1, 'Archived item', 'archived', 0);",
        );
        rawDb.execute('PRAGMA user_version = 4;');
      },
    );

    db = AppDatabase.forTesting(executor);
    final repo = NoteRepository(db);
    await repo.initialize();

    final profiles = await repo.watchProfiles().first;
    expect(profiles, hasLength(1));
    expect(profiles.first.showCheckboxes, isFalse);

    final todos = await repo.getTodoItems(1);
    expect(todos.map((t) => t.content).toList(), [
      'Buy coffee',
      'Call Alex',
      'Ship build',
    ]);
    expect(todos.every((t) => !t.isCompleted), isTrue);
    expect(todos.every((t) => t.noteId == 10), isTrue);

    await db.close();
  });

  testWidgets(
      '2. Sliding right advances to the next profile glass card and Edit mode locks horizontal swipe',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.upsertActiveNote(1, 'Personal focus');
      final work = await repo.createProfile('Work');
      await repo.upsertActiveNote(work.id, 'Work sprint');
      await repo.setActiveProfile(1);
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    expect(find.text('Personal focus'), findsOneWidget);

    // Slide right advances to next profile (Work).
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(140, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('Work sprint'), findsOneWidget);
    expect(find.text('Personal focus'), findsNothing);

    // Enter Edit mode via Pencil button -> horizontal swipe is locked so text selection isn't interrupted.
    await tester.tap(find.byKey(const ValueKey('card_pencil_button')));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(160, 0),
    );
    await tester.pumpAndSettle();

    // Still on Work profile in Edit mode.
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Work sprint'), findsOneWidget);

    await disposeApp(tester, db);
  });

  testWidgets(
      '3. Sliding left deletes the profile with 4s Undo restore and guards single default profile with Clear Todos',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.upsertActiveNote(1, 'Personal item');
      final work = await repo.createProfile('Work');
      await repo.upsertActiveNote(work.id, 'Work todo 1\nWork todo 2');
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    // Active profile is Work.
    expect(find.text('Work todo 1\nWork todo 2'), findsOneWidget);

    // Slide left deletes Work and transitions to Personal + shows floating Undo pill.
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('Personal item'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile_undo_pill')), findsOneWidget);
    expect(find.text('Deleted "Work"'), findsOneWidget);

    var profiles =
        await tester.runAsync(() => NoteRepository(db).watchProfiles().first);
    expect(profiles!.map((p) => p.name), ['Personal']);

    // Tap Undo within 4 seconds -> restores Work profile and all its todos.
    await tester.tap(find.byKey(const ValueKey('profile_undo_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile_undo_pill')), findsNothing);
    expect(find.text('Work todo 1\nWork todo 2'), findsOneWidget);

    profiles =
        await tester.runAsync(() => NoteRepository(db).watchProfiles().first);
    expect(profiles!.map((p) => p.name), containsAll(['Personal', 'Work']));

    // Delete Work again and let 4s timer expire cleanly.
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile_undo_pill')), findsOneWidget);

    await tester.pump(const Duration(seconds: 4, milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile_undo_pill')), findsNothing);

    // Now only 1 default profile (Personal) remains: sliding left offers Clear Todos instead of deleting.
    await tester.drag(
      find.byKey(const ValueKey('hero_note_card')),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('clear_todos_prompt_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm_clear_todos_button')));
    await tester.pumpAndSettle();

    expect(find.text('Personal item'), findsNothing);
    expect(find.text('Start typing...'), findsOneWidget);
    profiles =
        await tester.runAsync(() => NoteRepository(db).watchProfiles().first);
    expect(profiles, hasLength(1));
    expect(profiles!.first.name, 'Personal');

    await disposeApp(tester, db);
  });

  testWidgets(
      '4. Renaming and deleting profiles from MenuBottomSheet with Undo restore',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    late int workId;
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.upsertActiveNote(1, 'Personal note');
      final work = await repo.createProfile('Work');
      workId = work.id;
      await repo.upsertActiveNote(work.id, 'Deep work');
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    // Open MenuBottomSheet.
    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('profile_row_$workId')), findsOneWidget);

    // Tap Edit on Work -> rename to Studio & switch accent preset.
    await tester.tap(find.byKey(ValueKey('edit_profile_button_$workId')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile_edit_dialog')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('edit_profile_name_field')),
      'Studio',
    );
    await tester.tap(
      find.byKey(const ValueKey('profile_edit_theme_studio_frost')),
    );
    await tester.tap(find.byKey(const ValueKey('profile_edit_save_button')));
    await tester.pumpAndSettle();

    expect(find.text('Studio'), findsWidgets);

    // Delete Studio from MenuBottomSheet -> removes row & reveals Undo pill.
    await tester.tap(find.byKey(ValueKey('delete_profile_button_$workId')));
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('profile_row_$workId')), findsNothing);
    expect(find.byKey(const ValueKey('sheet_profile_undo_pill')), findsOneWidget);

    // Tap Undo inside sheet -> Studio is restored.
    await tester.tap(find.byKey(const ValueKey('sheet_profile_undo_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('profile_row_$workId')), findsOneWidget);

    await disposeApp(tester, db);
  });

  testWidgets(
      '5. Pencil tool enters Edit mode; Round Checkboxes toggle, reorder checked items to bottom with Delete button, uncheck restores up and hides Delete, and syncs Live/HomeWidget',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.upsertActiveNote(1, 'Buy milk\nCall Alex\nShip update');
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    // Starts in View mode with distraction-free text and Pencil button.
    expect(find.byKey(const ValueKey('card_pencil_button')), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);

    // Activate Go Live first to verify immediate sync on check/uncheck/delete.
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Live'), findsOneWidget);

    // Tap Pencil tool -> enters Edit mode with ○ / ✓ toggle chip in toolbar.
    await tester.tap(find.byKey(const ValueKey('card_pencil_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Done'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('card_checkbox_toggle_chip')),
      findsOneWidget,
    );

    // Toggle Round Checkboxes ON -> checkboxes appear for each todo row.
    await tester.tap(find.byKey(const ValueKey('card_checkbox_toggle_chip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    var todos =
        await tester.runAsync(() => NoteRepository(db).getTodoItems(1));
    expect(todos, hasLength(3));
    final milkTodo = todos!.firstWhere((t) => t.content == 'Buy milk');
    final alexTodo = todos.firstWhere((t) => t.content == 'Call Alex');
    final shipTodo = todos.firstWhere((t) => t.content == 'Ship update');

    expect(
      find.byKey(ValueKey('todo_checkbox_${milkTodo.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('todo_delete_${milkTodo.id}')),
      findsNothing,
    );

    // Tap Done -> returns to View mode with round checkboxes visible.
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Live'), findsOneWidget);
    expect(
      find.byKey(ValueKey('todo_checkbox_${milkTodo.id}')),
      findsOneWidget,
    );

    // Check "Buy milk" -> moves to bottom of list and reveals crimson Delete button.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_${milkTodo.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final milkTopAfterCheck =
        tester.getTopLeft(find.byKey(ValueKey('todo_row_${milkTodo.id}'))).dy;
    final alexTopAfterCheck =
        tester.getTopLeft(find.byKey(ValueKey('todo_row_${alexTodo.id}'))).dy;
    final shipTopAfterCheck =
        tester.getTopLeft(find.byKey(ValueKey('todo_row_${shipTodo.id}'))).dy;

    expect(milkTopAfterCheck, greaterThan(alexTopAfterCheck));
    expect(milkTopAfterCheck, greaterThan(shipTopAfterCheck));

    final deleteFinder = find.byKey(ValueKey('todo_delete_${milkTodo.id}'));
    expect(deleteFinder, findsOneWidget);
    final deleteIcon = tester.widget<Icon>(
      find.descendant(of: deleteFinder, matching: find.byType(Icon)),
    );
    expect(deleteIcon.color, OdotGlassPalette.studioCrimson);
    expect(deleteIcon.size, 16);

    // Live Surface & Home Widget received immediate update with checked item at bottom.
    expect(
      lockService.currentLiveNote?.content,
      'Call Alex\nShip update\n✓ Buy milk',
    );
    expect(
      widgetService.lastSyncedNote?.content,
      'Call Alex\nShip update\n✓ Buy milk',
    );

    // Uncheck "Buy milk" -> immediately hides Delete button and moves back up.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_${milkTodo.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(ValueKey('todo_delete_${milkTodo.id}')), findsNothing);
    final milkTopAfterUncheck =
        tester.getTopLeft(find.byKey(ValueKey('todo_row_${milkTodo.id}'))).dy;
    final alexTopAfterUncheck =
        tester.getTopLeft(find.byKey(ValueKey('todo_row_${alexTodo.id}'))).dy;
    expect(milkTopAfterUncheck, lessThan(alexTopAfterUncheck));
    expect(
      lockService.currentLiveNote?.content,
      'Buy milk\nCall Alex\nShip update',
    );

    // Check "Buy milk" again and tap Delete -> permanently removes it.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_${milkTodo.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(ValueKey('todo_delete_${milkTodo.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(ValueKey('todo_row_${milkTodo.id}')), findsNothing);
    expect(find.text('Buy milk'), findsNothing);
    expect(lockService.currentLiveNote?.content, 'Call Alex\nShip update');

    // Toggle Round Checkboxes OFF -> hides checkboxes cleanly.
    await tester.tap(find.byKey(const ValueKey('card_pencil_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey('card_checkbox_toggle_chip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.byKey(ValueKey('todo_checkbox_${alexTodo.id}')),
      findsNothing,
    );
    expect(find.text('Call Alex\nShip update'), findsOneWidget);

    await disposeApp(tester, db);
  });

  testWidgets(
      '6. Long-pressing card profile badge edits profile; Return/Enter in checkbox Edit mode creates next todo row; MenuBottomSheet toggles checkboxes per profile',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.createProfile('Work');
      await repo.setActiveProfile(1);
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    // Long-press top-left profile badge opens Edit Profile modal -> rename Personal to Home.
    await tester.longPress(
      find.byKey(const ValueKey('profile_badge_long_press_target')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile_edit_dialog')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('edit_profile_name_field')),
      'Home',
    );
    await tester.tap(find.byKey(const ValueKey('profile_edit_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsWidgets);

    // Toggle round checkboxes ON for Home via MenuBottomSheet per-profile chip.
    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_profile_checkbox_toggle_1')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();

    // Enter first todo and press Return/Enter (newline) -> creates next todo row smoothly.
    await tester.enterText(
      find.byKey(const ValueKey('note_text_field')),
      'First todo\nSecond todo',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('done_button')));
    await tester.pumpAndSettle();

    final todos =
        await tester.runAsync(() => NoteRepository(db).getTodoItems(1));
    expect(todos?.map((t) => t.content).toList(), ['First todo', 'Second todo']);
    expect(find.byKey(ValueKey('todo_checkbox_${todos![0].id}')), findsOneWidget);
    expect(find.byKey(ValueKey('todo_checkbox_${todos[1].id}')), findsOneWidget);

    await disposeApp(tester, db);
  });
}
