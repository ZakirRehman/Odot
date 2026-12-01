import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/presentation/providers/note_providers.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

void main() {
  late AppDatabase db;
  late NoteRepository repo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = NoteRepository(db);
    await repo.initialize();
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds default Personal profile and studio_obsidian theme', () async {
    final profiles = await repo.watchProfiles().first;
    final prefs = await repo.watchPreferences().first;

    expect(profiles, hasLength(1));
    expect(profiles.first.name, 'Personal');
    expect(profiles.first.themePreset, OdotThemePreset.studioObsidian);
    expect(prefs.activeProfileId, profiles.first.id);
    expect(prefs.fontStyle, OdotFontStyle.sans);
  });

  test('enforces single active note per profile on upsert', () async {
    final first = await repo.upsertActiveNote(1, 'Buy coffee');
    final second = await repo.upsertActiveNote(1, 'Buy coffee and oat milk');

    expect(second.id, first.id);
    expect(second.content, 'Buy coffee and oat milk');

    final active = await repo.getActiveNote(1);
    expect(active?.id, first.id);
    expect(active?.content, 'Buy coffee and oat milk');
  });

  test('archiveActiveNote clears active slot and disables live flag', () async {
    await repo.upsertActiveNote(1, 'Call dentist at 2pm');
    await repo.setActiveLive(1, true);

    final archived = await repo.archiveActiveNote(1);
    expect(archived?.status, NoteStatus.archived);
    expect(archived?.isLive, isFalse);

    final activeAfter = await repo.getActiveNote(1);
    expect(activeAfter, isNull);

    final history = await repo.watchHistoryNotes(1).first;
    expect(history, hasLength(1));
    expect(history.first.content, 'Call dentist at 2pm');
  });

  test('restoreNote moves archived note to active and archives prior active',
      () async {
    await repo.upsertActiveNote(1, 'Old task');
    final oldArchived = await repo.archiveActiveNote(1);

    await repo.upsertActiveNote(1, 'Current task');
    final restored = await repo.restoreNote(oldArchived!.id);

    expect(restored?.status, NoteStatus.active);
    expect(restored?.content, 'Old task');
    expect(restored?.isLive, isFalse);

    final activeNow = await repo.getActiveNote(1);
    expect(activeNow?.id, oldArchived.id);

    final history = await repo.watchHistoryNotes(1).first;
    expect(history.map((n) => n.content), contains('Current task'));
  });

  test('purgeExpiredTrash deletes only soft-deleted notes older than 7 days',
      () async {
    await repo.upsertActiveNote(1, 'Recent trash');
    final recentTrash = await repo.trashActiveNote(1);

    await repo.upsertActiveNote(1, 'Expired trash');
    final expiredTrash = await repo.trashActiveNote(1);

    // Backdate expired trash row by 8 days
    await (db.update(db.notes)..where((t) => t.id.equals(expiredTrash!.id)))
        .write(
      NotesCompanion(
        updatedAt: Value(DateTime.now().subtract(const Duration(days: 8))),
      ),
    );

    final purgedCount = await repo.purgeExpiredTrash();
    expect(purgedCount, 1);

    final history = await repo.watchHistoryNotes(1, includeDeleted: true).first;
    expect(history.map((n) => n.id), [recentTrash!.id]);
  });

  test('profiles isolate active notes and theme presets independently',
      () async {
    await repo.upsertActiveNote(1, 'Personal note');
    final work = await repo.createProfile('Work');
    await repo.updateProfileTheme(work.id, OdotThemePreset.studioFrost);
    await repo.upsertActiveNote(work.id, 'Work note');

    final personalActive = await repo.getActiveNote(1);
    final workActive = await repo.getActiveNote(work.id);

    expect(personalActive?.content, 'Personal note');
    expect(workActive?.content, 'Work note');

    final profiles = await repo.watchProfiles().first;
    expect(
      profiles.firstWhere((p) => p.id == work.id).themePreset,
      OdotThemePreset.studioFrost,
    );
  });

  test('NoteActionsController serializes concurrent toggleLive calls', () async {
    final lockService =
        StubLockScreenService(capabilities: const DeviceCapabilities.modern());
    final widgetService = StubHomeWidgetService();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
      ],
    );
    addTearDown(container.dispose);

    // Wait for initial streams to emit.
    await container.read(profilesStreamProvider.future);
    await container.read(preferencesStreamProvider.future);

    final actions = container.read(noteActionsProvider);
    await actions.commitNote('Concurrent toggle note');

    // 3 concurrent toggles: false -> true -> false -> true.
    await Future.wait([
      actions.toggleLive(),
      actions.toggleLive(),
      actions.toggleLive(),
    ]);

    final active = await repo.getActiveNote(1);
    expect(active?.isLive, isTrue);
    expect(lockService.currentLiveNote?.isLive, isTrue);
    expect(widgetService.lastSyncedNote?.isLive, isTrue);
  });

  test(
      'NoteActionsController resets isLive to false and surfaces settings prompt on permission denied',
      () async {
    final lockService = StubLockScreenService(
      capabilities: const DeviceCapabilities.modern(),
      nextOutcome: const LiveSurfaceOutcome(
        status: LiveSurfaceStatus.permissionDenied,
        permission: 'denied',
        shown: false,
        mode: 'notification_fallback',
        message: 'Enable notifications in Settings to pin Live notes.',
      ),
    );
    final widgetService = StubHomeWidgetService();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
      ],
    );
    addTearDown(container.dispose);

    await container.read(profilesStreamProvider.future);
    await container.read(preferencesStreamProvider.future);

    final actions = container.read(noteActionsProvider);
    await actions.commitNote('Permission gated note');
    final result = await actions.toggleLive();

    expect(result?.isLive, isFalse);
    final active = await repo.getActiveNote(1);
    expect(active?.isLive, isFalse);
    expect(lockService.currentLiveNote, isNull);

    final outcome = container.read(liveSurfaceOutcomeProvider);
    expect(outcome?.isPermissionDenied, isTrue);
    expect(outcome?.permission, 'denied');
    expect(outcome?.shown, isFalse);
    expect(
      outcome?.message,
      'Enable notifications in Settings to pin Live notes.',
    );
    expect(widgetService.lastSyncedNote?.isLive, isFalse);
  });
}
