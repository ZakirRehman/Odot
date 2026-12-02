import 'package:drift/drift.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/models/profile_model.dart';

/// Immutable snapshot used for `.odot` JSON backup export & transactional restore.
class OdotBackupSnapshot {
  const OdotBackupSnapshot({
    required this.profiles,
    required this.notes,
    required this.preferences,
    this.todos = const [],
  });

  final List<ProfileModel> profiles;
  final List<NoteModel> notes;
  final AppPreferencesModel preferences;
  final List<TodoItemModel> todos;
}

/// Snapshot captured when deleting a profile so the 4-second Undo bar can
/// restore the profile, its notes, and its todo items atomically.
class DeletedProfileSnapshot {
  const DeletedProfileSnapshot({
    required this.profile,
    required this.notes,
    required this.todos,
    required this.wasActive,
    this.nextProfile,
  });

  final ProfileModel profile;
  final List<NoteModel> notes;
  final List<TodoItemModel> todos;
  final bool wasActive;
  final ProfileModel? nextProfile;
}

/// Local repository contract enforcing the strict "one active note per
/// profile" domain constraint, archive/trash lifecycle, and local preferences.
abstract interface class NoteRepository {
  factory NoteRepository(AppDatabase db) = DriftNoteRepository;

  Future<void> initialize();
  Stream<List<ProfileModel>> watchProfiles();
  Stream<AppPreferencesModel> watchPreferences();
  Stream<NoteModel?> watchActiveNote(int profileId);
  Stream<List<TodoItemModel>> watchTodoItems(int profileId);
  Stream<Set<int>> watchLiveProfileIds();
  Stream<List<NoteModel>> watchHistoryNotes(
    int profileId, {
    String query = '',
    bool includeDeleted = true,
  });
  Future<NoteModel?> getActiveNote(int profileId);
  Future<List<TodoItemModel>> getTodoItems(int profileId);
  Future<NoteModel> upsertActiveNote(int profileId, String content);
  Future<TodoItemModel> addTodoItem(
    int profileId,
    String content, {
    bool isCompleted = false,
  });
  Future<void> updateTodoItemContent(int todoId, String content);
  Future<TodoItemModel?> setTodoScheduledTime(
    int todoId, {
    int? hour,
    int? minute,
  });
  Future<TodoItemModel?> setTodoCompleted(int todoId, bool isCompleted);
  Future<TodoItemModel?> toggleTodoItem(int todoId);
  Future<List<TodoItemModel>> getAllScheduledTodos();
  Future<void> deleteTodoItem(int todoId);
  Future<void> pruneEmptyTodoItems(int profileId);
  Future<void> clearActiveTodos(int profileId);
  Future<void> clearEmptyActiveNote(int profileId);
  Future<NoteModel?> setActiveLive(int profileId, bool isLive);
  Future<NoteModel?> archiveActiveNote(int profileId);
  Future<NoteModel?> trashActiveNote(int profileId);
  Future<NoteModel?> restoreNote(int noteId);
  Future<void> deleteNotePermanently(int noteId);
  Future<int> purgeExpiredTrash({Duration retention = const Duration(days: 7)});
  Future<ProfileModel> createProfile(
    String name, {
    OdotThemePreset themePreset = OdotThemePreset.studioObsidian,
  });
  Future<void> setActiveProfile(int profileId);
  Future<void> renameProfile(int profileId, String name);
  Future<void> updateProfileTheme(int profileId, OdotThemePreset preset);
  Future<void> updateProfileShowCheckboxes(int profileId, bool showCheckboxes);
  Future<DeletedProfileSnapshot?> deleteProfile(int profileId);
  Future<ProfileModel?> restoreDeletedProfile(DeletedProfileSnapshot snapshot);
  Future<void> updateFontStyle(OdotFontStyle fontStyle);
  Future<void> updateWallpaperPath(String? path);
  Future<void> updateQuickStartKeyboard(bool enabled);
  Future<void> updateAutoGoLiveOnVoice(bool enabled);
  Future<void> updateHasCompletedOnboarding(bool completed);
  Future<void> updateHasSeenSplash(bool seen);
  Future<void> updateHapticsEnabled(bool enabled);
  Future<AppPreferencesModel> getPreferences();
  Future<OdotBackupSnapshot> exportSnapshot();
  Future<void> importSnapshot(OdotBackupSnapshot snapshot);
}

/// Drift/SQLite implementation of [NoteRepository] used on iOS, Android, and desktop.
class DriftNoteRepository implements NoteRepository {
  DriftNoteRepository(this._db);

  final AppDatabase _db;

  /// Runs startup maintenance (purges soft-deleted notes older than 7 days).
  @override
  Future<void> initialize() async {
    await purgeExpiredTrash();
  }

  @override
  Stream<List<ProfileModel>> watchProfiles() {
    final query = _db.select(_db.profiles)
      ..orderBy([(t) => OrderingTerm.asc(t.id)]);
    return query.watch().map((rows) => rows.map(_mapProfile).toList());
  }

  @override
  Stream<AppPreferencesModel> watchPreferences() {
    final query = _db.select(_db.appPreferences)
      ..where((tbl) => tbl.id.equals(1));
    return query.watchSingleOrNull().map((row) {
      if (row == null) {
        return const AppPreferencesModel(
          activeProfileId: 1,
          fontStyle: OdotFontStyle.sans,
        );
      }
      return AppPreferencesModel(
        activeProfileId: row.activeProfileId,
        fontStyle: OdotFontStyle.fromId(row.fontStyle),
        wallpaperPath: row.wallpaperPath,
        quickStartKeyboard: row.quickStartKeyboard,
        autoGoLiveOnVoice: row.autoGoLiveOnVoice,
        hasCompletedOnboarding: row.hasCompletedOnboarding,
        hasSeenSplash: row.hasSeenSplash,
        hapticsEnabled: row.hapticsEnabled,
      );
    });
  }

  @override
  Stream<NoteModel?> watchActiveNote(int profileId) {
    final query = _db.select(_db.notes)
      ..where(
        (tbl) =>
            tbl.profileId.equals(profileId) &
            tbl.status.equals(NoteStatus.active.value),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
      ..limit(1);
    return query.watchSingleOrNull().map((row) => row == null ? null : _mapNote(row));
  }

  @override
  Stream<List<TodoItemModel>> watchTodoItems(int profileId) {
    final query = _db.select(_db.todoItems)
      ..where((tbl) => tbl.profileId.equals(profileId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.isCompleted),
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.id),
      ]);
    return query.watch().map(
          (rows) => rows.map(_mapTodoItem).toList(growable: false),
        );
  }

  @override
  Stream<Set<int>> watchLiveProfileIds() {
    final query = _db.select(_db.notes)
      ..where(
        (tbl) =>
            tbl.status.equals(NoteStatus.active.value) & tbl.isLive.equals(true),
      );
    return query.watch().map((rows) => rows.map((r) => r.profileId).toSet());
  }

  @override
  Stream<List<NoteModel>> watchHistoryNotes(
    int profileId, {
    String query = '',
    bool includeDeleted = true,
  }) {
    final normalized = query.trim().toLowerCase();
    final statuses = includeDeleted
        ? [NoteStatus.archived.value, NoteStatus.deleted.value]
        : [NoteStatus.archived.value];

    final selectQuery = _db.select(_db.notes)
      ..where(
        (tbl) =>
            tbl.profileId.equals(profileId) & tbl.status.isIn(statuses),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);

    return selectQuery.watch().map((rows) {
      final mapped = rows.map(_mapNote);
      if (normalized.isEmpty) {
        return mapped.toList(growable: false);
      }
      return mapped
          .where((n) => n.content.toLowerCase().contains(normalized))
          .toList(growable: false);
    });
  }

  @override
  Future<NoteModel?> getActiveNote(int profileId) async {
    final row = await (_db.select(_db.notes)
          ..where(
            (tbl) =>
                tbl.profileId.equals(profileId) &
                tbl.status.equals(NoteStatus.active.value),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : _mapNote(row);
  }

  @override
  Future<List<TodoItemModel>> getTodoItems(int profileId) async {
    final rows = await (_db.select(_db.todoItems)
          ..where((tbl) => tbl.profileId.equals(profileId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.isCompleted),
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return rows.map(_mapTodoItem).toList(growable: false);
  }

  /// Creates or updates the single active note for [profileId] and syncs its
  /// line items into [TodoItems].
  @override
  Future<NoteModel> upsertActiveNote(int profileId, String content) async {
    return _db.transaction(() async {
      final now = DateTime.now();
      final existing = await (_db.select(_db.notes)
            ..where(
              (tbl) =>
                  tbl.profileId.equals(profileId) &
                  tbl.status.equals(NoteStatus.active.value),
            )
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .get();

      late final Note savedRow;
      if (existing.isNotEmpty) {
        final primary = existing.first;
        // Guard against any duplicate active rows by deleting extras.
        for (var i = 1; i < existing.length; i++) {
          await (_db.delete(_db.notes)
                ..where((t) => t.id.equals(existing[i].id)))
              .go();
        }
        await (_db.update(_db.notes)..where((t) => t.id.equals(primary.id)))
            .write(
          NotesCompanion(
            content: Value(content),
            updatedAt: Value(now),
          ),
        );
        savedRow = await (_db.select(_db.notes)
              ..where((t) => t.id.equals(primary.id)))
            .getSingle();
      } else {
        final id = await _db.into(_db.notes).insert(
              NotesCompanion.insert(
                profileId: profileId,
                content: content,
                status: Value(NoteStatus.active.value),
                isLive: const Value(false),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
        savedRow = await (_db.select(_db.notes)
              ..where((t) => t.id.equals(id)))
            .getSingle();
      }

      await _syncTodosFromTextLocked(profileId, savedRow.id, content, now);
      return _mapNote(savedRow);
    });
  }

  Future<void> _syncTodosFromTextLocked(
    int profileId,
    int noteId,
    String content,
    DateTime now,
  ) async {
    final existingRows = await (_db.select(_db.todoItems)
          ..where((tbl) => tbl.profileId.equals(profileId))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder), (t) => OrderingTerm.asc(t.id)]))
        .get();

    final existingByText = <String, List<TodoItem>>{};
    for (final row in existingRows) {
      final key = row.content.trim();
      if (key.isEmpty) continue;
      existingByText.putIfAbsent(key, () => []).add(row);
    }

    final lines = content
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    await (_db.delete(_db.todoItems)
          ..where((tbl) => tbl.profileId.equals(profileId)))
        .go();

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final matches = existingByText[line];
      final preserved =
          (matches != null && matches.isNotEmpty) ? matches.removeAt(0) : null;
      await _db.into(_db.todoItems).insert(
            TodoItemsCompanion.insert(
              profileId: profileId,
              noteId: Value(noteId),
              content: line,
              isCompleted: Value(preserved?.isCompleted ?? false),
              sortOrder: Value(i),
              scheduledHour: Value(preserved?.scheduledHour),
              scheduledMinute: Value(preserved?.scheduledMinute),
              createdAt: Value(preserved?.createdAt ?? now),
              updatedAt: Value(now),
            ),
          );
    }
  }

  Future<NoteModel?> _syncActiveNoteFromTodosLocked(int profileId) async {
    final now = DateTime.now();
    final todos = await (_db.select(_db.todoItems)
          ..where((tbl) => tbl.profileId.equals(profileId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.isCompleted),
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final nonEmpty = todos
        .map((t) => t.content.trim())
        .where((text) => text.isNotEmpty)
        .toList(growable: false);
    final joinedContent = nonEmpty.join('\n');

    final existingActive = await getActiveNote(profileId);
    if (joinedContent.isEmpty) {
      if (existingActive != null) {
        await (_db.delete(_db.notes)
              ..where((t) => t.id.equals(existingActive.id)))
            .go();
      }
      return null;
    }

    if (existingActive != null) {
      await (_db.update(_db.notes)
            ..where((t) => t.id.equals(existingActive.id)))
          .write(
        NotesCompanion(
          content: Value(joinedContent),
          updatedAt: Value(now),
        ),
      );
      await (_db.update(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId)))
          .write(TodoItemsCompanion(noteId: Value(existingActive.id)));
      final updated = await (_db.select(_db.notes)
            ..where((t) => t.id.equals(existingActive.id)))
          .getSingle();
      return _mapNote(updated);
    }

    final noteId = await _db.into(_db.notes).insert(
          NotesCompanion.insert(
            profileId: profileId,
            content: joinedContent,
            status: Value(NoteStatus.active.value),
            isLive: const Value(false),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await (_db.update(_db.todoItems)
          ..where((t) => t.profileId.equals(profileId)))
        .write(TodoItemsCompanion(noteId: Value(noteId)));
    final created = await (_db.select(_db.notes)
          ..where((t) => t.id.equals(noteId)))
        .getSingle();
    return _mapNote(created);
  }

  @override
  Future<TodoItemModel> addTodoItem(
    int profileId,
    String content, {
    bool isCompleted = false,
  }) async {
    return _db.transaction(() async {
      final now = DateTime.now();
      final existing = await (_db.select(_db.todoItems)
            ..where((tbl) => tbl.profileId.equals(profileId)))
          .get();
      final maxOrder = existing.isEmpty
          ? -1
          : existing
              .map((r) => r.sortOrder)
              .reduce((a, b) => a > b ? a : b);
      final active = await getActiveNote(profileId);
      final id = await _db.into(_db.todoItems).insert(
            TodoItemsCompanion.insert(
              profileId: profileId,
              noteId: Value(active?.id),
              content: content,
              isCompleted: Value(isCompleted),
              sortOrder: Value(maxOrder + 1),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await _syncActiveNoteFromTodosLocked(profileId);
      final row = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      return _mapTodoItem(row);
    });
  }

  @override
  Future<void> updateTodoItemContent(int todoId, String content) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingleOrNull();
      if (existing == null) return;
      await (_db.update(_db.todoItems)..where((t) => t.id.equals(todoId))).write(
        TodoItemsCompanion(
          content: Value(content),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _syncActiveNoteFromTodosLocked(existing.profileId);
    });
  }

  @override
  Future<TodoItemModel?> setTodoScheduledTime(
    int todoId, {
    int? hour,
    int? minute,
  }) async {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingleOrNull();
      if (existing == null) return null;
      await (_db.update(_db.todoItems)..where((t) => t.id.equals(todoId))).write(
        TodoItemsCompanion(
          scheduledHour: Value(hour),
          scheduledMinute: Value(minute),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _syncActiveNoteFromTodosLocked(existing.profileId);
      final updated = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingle();
      return _mapTodoItem(updated);
    });
  }

  @override
  Future<TodoItemModel?> setTodoCompleted(int todoId, bool isCompleted) async {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingleOrNull();
      if (existing == null) return null;
      await (_db.update(_db.todoItems)..where((t) => t.id.equals(todoId))).write(
        TodoItemsCompanion(
          isCompleted: Value(isCompleted),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _syncActiveNoteFromTodosLocked(existing.profileId);
      final updated = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingle();
      return _mapTodoItem(updated);
    });
  }

  @override
  Future<TodoItemModel?> toggleTodoItem(int todoId) async {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingleOrNull();
      if (existing == null) return null;
      final nextCompleted = !existing.isCompleted;
      await (_db.update(_db.todoItems)..where((t) => t.id.equals(todoId))).write(
        TodoItemsCompanion(
          isCompleted: Value(nextCompleted),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _syncActiveNoteFromTodosLocked(existing.profileId);
      final updated = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingle();
      return _mapTodoItem(updated);
    });
  }

  @override
  Future<List<TodoItemModel>> getAllScheduledTodos() async {
    final rows = await (_db.select(_db.todoItems)
          ..where(
            (t) =>
                t.scheduledHour.isNotNull() &
                t.scheduledMinute.isNotNull() &
                t.isCompleted.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    return rows.map(_mapTodoItem).toList(growable: false);
  }

  @override
  Future<void> deleteTodoItem(int todoId) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.todoItems)
            ..where((t) => t.id.equals(todoId)))
          .getSingleOrNull();
      if (existing == null) return;
      await (_db.delete(_db.todoItems)..where((t) => t.id.equals(todoId))).go();
      await _syncActiveNoteFromTodosLocked(existing.profileId);
    });
  }

  @override
  Future<void> pruneEmptyTodoItems(int profileId) async {
    await _db.transaction(() async {
      final rows = await (_db.select(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId)))
          .get();
      for (final row in rows) {
        if (row.content.trim().isEmpty) {
          await (_db.delete(_db.todoItems)..where((t) => t.id.equals(row.id)))
              .go();
        }
      }
      await _syncActiveNoteFromTodosLocked(profileId);
    });
  }

  @override
  Future<void> clearActiveTodos(int profileId) async {
    await _db.transaction(() async {
      await (_db.delete(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId)))
          .go();
      await (_db.delete(_db.notes)
            ..where(
              (t) =>
                  t.profileId.equals(profileId) &
                  t.status.equals(NoteStatus.active.value),
            ))
          .go();
    });
  }

  /// Removes active note row if its text is completely empty.
  @override
  Future<void> clearEmptyActiveNote(int profileId) async {
    await _db.transaction(() async {
      final active = await getActiveNote(profileId);
      if (active != null && active.content.trim().isEmpty) {
        await (_db.delete(_db.notes)..where((t) => t.id.equals(active.id))).go();
      }
      final todos = await (_db.select(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId)))
          .get();
      if (todos.every((t) => t.content.trim().isEmpty)) {
        await (_db.delete(_db.todoItems)
              ..where((t) => t.profileId.equals(profileId)))
            .go();
      }
    });
  }

  @override
  Future<NoteModel?> setActiveLive(int profileId, bool isLive) async {
    return _db.transaction(() async {
      final active = await getActiveNote(profileId);
      if (active == null || active.content.trim().isEmpty) {
        return null;
      }
      final now = DateTime.now();
      await (_db.update(_db.notes)..where((t) => t.id.equals(active.id)))
          .write(
        NotesCompanion(
          isLive: Value(isLive),
          updatedAt: Value(now),
        ),
      );
      final updated = await (_db.select(_db.notes)
            ..where((t) => t.id.equals(active.id)))
          .getSingle();
      return _mapNote(updated);
    });
  }

  @override
  Future<NoteModel?> archiveActiveNote(int profileId) async {
    return _transitionActiveNote(profileId, NoteStatus.archived);
  }

  @override
  Future<NoteModel?> trashActiveNote(int profileId) async {
    return _transitionActiveNote(profileId, NoteStatus.deleted);
  }

  Future<NoteModel?> _transitionActiveNote(
    int profileId,
    NoteStatus targetStatus,
  ) async {
    return _db.transaction(() async {
      final active = await getActiveNote(profileId);
      if (active == null) return null;

      if (active.content.trim().isEmpty) {
        await (_db.delete(_db.notes)..where((t) => t.id.equals(active.id)))
            .go();
        return null;
      }

      final now = DateTime.now();
      await (_db.update(_db.notes)..where((t) => t.id.equals(active.id)))
          .write(
        NotesCompanion(
          status: Value(targetStatus.value),
          isLive: const Value(false),
          updatedAt: Value(now),
        ),
      );
      await (_db.delete(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId)))
          .go();
      final updated = await (_db.select(_db.notes)
            ..where((t) => t.id.equals(active.id)))
          .getSingle();
      return _mapNote(updated);
    });
  }

  /// Restores an archived or soft-deleted note back to the active card slot.
  /// If a non-empty active note currently occupies the slot, it is safely
  /// moved to Archive first so no work is lost.
  @override
  Future<NoteModel?> restoreNote(int noteId) async {
    return _db.transaction(() async {
      final target = await (_db.select(_db.notes)
            ..where((t) => t.id.equals(noteId)))
          .getSingleOrNull();
      if (target == null) return null;

      final now = DateTime.now();
      final existingActive = await getActiveNote(target.profileId);
      if (existingActive != null && existingActive.id != target.id) {
        if (existingActive.hasText) {
          await (_db.update(_db.notes)
                ..where((t) => t.id.equals(existingActive.id)))
              .write(
            NotesCompanion(
              status: Value(NoteStatus.archived.value),
              isLive: const Value(false),
              updatedAt: Value(now),
            ),
          );
        } else {
          await (_db.delete(_db.notes)
                ..where((t) => t.id.equals(existingActive.id)))
              .go();
        }
      }

      await (_db.update(_db.notes)..where((t) => t.id.equals(target.id)))
          .write(
        NotesCompanion(
          status: Value(NoteStatus.active.value),
          isLive: const Value(false),
          updatedAt: Value(now),
        ),
      );
      await _syncTodosFromTextLocked(
        target.profileId,
        target.id,
        target.content,
        now,
      );
      final restored = await (_db.select(_db.notes)
            ..where((t) => t.id.equals(target.id)))
          .getSingle();
      return _mapNote(restored);
    });
  }

  @override
  Future<void> deleteNotePermanently(int noteId) async {
    await (_db.delete(_db.notes)..where((t) => t.id.equals(noteId))).go();
  }

  /// Permanently removes soft-deleted notes older than [retention] (7 days).
  @override
  Future<int> purgeExpiredTrash({
    Duration retention = const Duration(days: 7),
  }) async {
    final cutoff = DateTime.now().subtract(retention);
    return (_db.delete(_db.notes)
          ..where(
            (tbl) =>
                tbl.status.equals(NoteStatus.deleted.value) &
                tbl.updatedAt.isSmallerThanValue(cutoff),
          ))
        .go();
  }

  @override
  Future<ProfileModel> createProfile(
    String name, {
    OdotThemePreset themePreset = OdotThemePreset.studioObsidian,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 32) {
      throw ArgumentError('Profile name must be 1–32 characters.');
    }
    final id = await _db.into(_db.profiles).insert(
          ProfilesCompanion.insert(
            name: trimmed,
            themeId: Value(themePreset.id),
          ),
        );
    await setActiveProfile(id);
    final row = await (_db.select(_db.profiles)..where((t) => t.id.equals(id)))
        .getSingle();
    return _mapProfile(row);
  }

  @override
  Future<void> setActiveProfile(int profileId) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(activeProfileId: Value(profileId)),
    );
  }

  @override
  Future<void> renameProfile(int profileId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 32) {
      throw ArgumentError('Profile name must be 1–32 characters.');
    }
    await (_db.update(_db.profiles)..where((t) => t.id.equals(profileId)))
        .write(ProfilesCompanion(name: Value(trimmed)));
  }

  @override
  Future<void> updateProfileTheme(int profileId, OdotThemePreset preset) async {
    await (_db.update(_db.profiles)..where((t) => t.id.equals(profileId)))
        .write(ProfilesCompanion(themeId: Value(preset.id)));
  }

  @override
  Future<void> updateProfileShowCheckboxes(
    int profileId,
    bool showCheckboxes,
  ) async {
    await (_db.update(_db.profiles)..where((t) => t.id.equals(profileId)))
        .write(ProfilesCompanion(showCheckboxes: Value(showCheckboxes)));
  }

  @override
  Future<DeletedProfileSnapshot?> deleteProfile(int profileId) async {
    return _db.transaction(() async {
      final allProfiles = await (_db.select(_db.profiles)
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();
      if (allProfiles.length <= 1) {
        return null;
      }

      final targetIdx = allProfiles.indexWhere((p) => p.id == profileId);
      if (targetIdx == -1) return null;

      final targetProfile = _mapProfile(allProfiles[targetIdx]);
      final noteRows = await (_db.select(_db.notes)
            ..where((t) => t.profileId.equals(profileId))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();
      final todoRows = await (_db.select(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .get();

      final prefRow = await (_db.select(_db.appPreferences)
            ..where((t) => t.id.equals(1)))
          .getSingleOrNull();
      final wasActive = prefRow?.activeProfileId == profileId;

      final remaining = allProfiles.where((p) => p.id != profileId).toList();
      final nextProfile = remaining[targetIdx < remaining.length ? targetIdx : 0];

      await (_db.delete(_db.todoItems)
            ..where((t) => t.profileId.equals(profileId)))
          .go();
      await (_db.delete(_db.notes)
            ..where((t) => t.profileId.equals(profileId)))
          .go();
      await (_db.delete(_db.profiles)..where((t) => t.id.equals(profileId)))
          .go();

      if (wasActive) {
        await setActiveProfile(nextProfile.id);
      }

      return DeletedProfileSnapshot(
        profile: targetProfile,
        notes: noteRows.map(_mapNote).toList(growable: false),
        todos: todoRows.map(_mapTodoItem).toList(growable: false),
        wasActive: wasActive,
        nextProfile: _mapProfile(nextProfile),
      );
    });
  }

  @override
  Future<ProfileModel?> restoreDeletedProfile(
    DeletedProfileSnapshot snapshot,
  ) async {
    return _db.transaction(() async {
      final profile = snapshot.profile;
      await _db.into(_db.profiles).insert(
            ProfilesCompanion.insert(
              id: Value(profile.id),
              name: profile.name,
              themeId: Value(profile.themePreset.id),
              showCheckboxes: Value(profile.showCheckboxes),
              createdAt: Value(profile.createdAt),
            ),
            mode: InsertMode.insertOrReplace,
          );

      for (final note in snapshot.notes) {
        await _db.into(_db.notes).insert(
              NotesCompanion.insert(
                id: Value(note.id),
                profileId: note.profileId,
                content: note.content,
                status: Value(note.status.value),
                isLive: Value(note.isLive),
                createdAt: Value(note.createdAt),
                updatedAt: Value(note.updatedAt),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final todo in snapshot.todos) {
        await _db.into(_db.todoItems).insert(
              TodoItemsCompanion.insert(
                id: Value(todo.id),
                profileId: todo.profileId,
                noteId: Value(todo.noteId),
                content: todo.content,
                isCompleted: Value(todo.isCompleted),
                sortOrder: Value(todo.sortOrder),
                scheduledHour: Value(todo.scheduledHour),
                scheduledMinute: Value(todo.scheduledMinute),
                createdAt: Value(todo.createdAt),
                updatedAt: Value(todo.updatedAt),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      if (snapshot.wasActive) {
        await setActiveProfile(profile.id);
      }
      return profile;
    });
  }

  @override
  Future<void> updateFontStyle(OdotFontStyle fontStyle) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(fontStyle: Value(fontStyle.id)),
    );
  }

  @override
  Future<void> updateWallpaperPath(String? path) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(wallpaperPath: Value(path)),
    );
  }

  @override
  Future<void> updateQuickStartKeyboard(bool enabled) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(quickStartKeyboard: Value(enabled)),
    );
  }

  @override
  Future<void> updateAutoGoLiveOnVoice(bool enabled) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(autoGoLiveOnVoice: Value(enabled)),
    );
  }

  @override
  Future<void> updateHasCompletedOnboarding(bool completed) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(hasCompletedOnboarding: Value(completed)),
    );
  }

  @override
  Future<void> updateHasSeenSplash(bool seen) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(hasSeenSplash: Value(seen)),
    );
  }

  @override
  Future<void> updateHapticsEnabled(bool enabled) async {
    await (_db.update(_db.appPreferences)..where((t) => t.id.equals(1))).write(
      AppPreferencesCompanion(hapticsEnabled: Value(enabled)),
    );
  }

  @override
  Future<AppPreferencesModel> getPreferences() async {
    final prefRow = await (_db.select(_db.appPreferences)
          ..where((t) => t.id.equals(1)))
        .getSingleOrNull();
    if (prefRow == null) {
      return const AppPreferencesModel(
        activeProfileId: 1,
        fontStyle: OdotFontStyle.sans,
      );
    }
    return AppPreferencesModel(
      activeProfileId: prefRow.activeProfileId,
      fontStyle: OdotFontStyle.fromId(prefRow.fontStyle),
      wallpaperPath: prefRow.wallpaperPath,
      quickStartKeyboard: prefRow.quickStartKeyboard,
      autoGoLiveOnVoice: prefRow.autoGoLiveOnVoice,
      hasCompletedOnboarding: prefRow.hasCompletedOnboarding,
      hasSeenSplash: prefRow.hasSeenSplash,
      hapticsEnabled: prefRow.hapticsEnabled,
    );
  }

  @override
  Future<OdotBackupSnapshot> exportSnapshot() async {
    final profileRows = await (_db.select(_db.profiles)
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    final noteRows = await (_db.select(_db.notes)
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    final todoRows = await (_db.select(_db.todoItems)
          ..orderBy([
            (t) => OrderingTerm.asc(t.profileId),
            (t) => OrderingTerm.asc(t.isCompleted),
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    final prefRow = await (_db.select(_db.appPreferences)
          ..where((t) => t.id.equals(1)))
        .getSingleOrNull();

    final prefs = prefRow == null
        ? const AppPreferencesModel(
            activeProfileId: 1,
            fontStyle: OdotFontStyle.sans,
          )
        : AppPreferencesModel(
            activeProfileId: prefRow.activeProfileId,
            fontStyle: OdotFontStyle.fromId(prefRow.fontStyle),
            wallpaperPath: prefRow.wallpaperPath,
            quickStartKeyboard: prefRow.quickStartKeyboard,
            autoGoLiveOnVoice: prefRow.autoGoLiveOnVoice,
            hasCompletedOnboarding: prefRow.hasCompletedOnboarding,
            hasSeenSplash: prefRow.hasSeenSplash,
            hapticsEnabled: prefRow.hapticsEnabled,
          );

    return OdotBackupSnapshot(
      profiles: profileRows.map(_mapProfile).toList(growable: false),
      notes: noteRows.map(_mapNote).toList(growable: false),
      preferences: prefs,
      todos: todoRows.map(_mapTodoItem).toList(growable: false),
    );
  }

  @override
  Future<void> importSnapshot(OdotBackupSnapshot snapshot) async {
    await _db.transaction(() async {
      await _db.delete(_db.todoItems).go();
      await _db.delete(_db.notes).go();
      await _db.delete(_db.profiles).go();

      for (final profile in snapshot.profiles) {
        await _db.into(_db.profiles).insert(
              ProfilesCompanion.insert(
                id: Value(profile.id),
                name: profile.name,
                themeId: Value(profile.themePreset.id),
                showCheckboxes: Value(profile.showCheckboxes),
                createdAt: Value(profile.createdAt),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      // Enforce at most one active note per profile on import as well.
      final seenActiveProfiles = <int>{};
      final activeNotesByProfile = <int, NoteModel>{};
      for (final note in snapshot.notes) {
        var status = note.status;
        var isLive = note.isLive;
        if (status == NoteStatus.active) {
          if (seenActiveProfiles.contains(note.profileId)) {
            status = NoteStatus.archived;
            isLive = false;
          } else {
            seenActiveProfiles.add(note.profileId);
            activeNotesByProfile[note.profileId] = note;
          }
        } else {
          isLive = false;
        }
        await _db.into(_db.notes).insert(
              NotesCompanion.insert(
                id: Value(note.id),
                profileId: note.profileId,
                content: note.content,
                status: Value(status.value),
                isLive: Value(isLive),
                createdAt: Value(note.createdAt),
                updatedAt: Value(note.updatedAt),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      if (snapshot.todos.isNotEmpty) {
        for (final todo in snapshot.todos) {
          await _db.into(_db.todoItems).insert(
                TodoItemsCompanion.insert(
                  id: Value(todo.id),
                  profileId: todo.profileId,
                  noteId: Value(todo.noteId),
                  content: todo.content,
                  isCompleted: Value(todo.isCompleted),
                  sortOrder: Value(todo.sortOrder),
                  scheduledHour: Value(todo.scheduledHour),
                  scheduledMinute: Value(todo.scheduledMinute),
                  createdAt: Value(todo.createdAt),
                  updatedAt: Value(todo.updatedAt),
                ),
                mode: InsertMode.insertOrReplace,
              );
        }
      } else {
        // Legacy v1 backup: derive TodoItems from active notes.
        for (final activeNote in activeNotesByProfile.values) {
          await _syncTodosFromTextLocked(
            activeNote.profileId,
            activeNote.id,
            activeNote.content,
            activeNote.updatedAt,
          );
        }
      }

      final prefs = snapshot.preferences;
      await _db.into(_db.appPreferences).insert(
            AppPreferencesCompanion.insert(
              id: const Value(1),
              activeProfileId: Value(prefs.activeProfileId),
              fontStyle: Value(prefs.fontStyle.id),
              wallpaperPath: Value(prefs.wallpaperPath),
              quickStartKeyboard: Value(prefs.quickStartKeyboard),
              autoGoLiveOnVoice: Value(prefs.autoGoLiveOnVoice),
              hasCompletedOnboarding: Value(prefs.hasCompletedOnboarding),
              hasSeenSplash: Value(prefs.hasSeenSplash),
              hapticsEnabled: Value(prefs.hapticsEnabled),
            ),
            mode: InsertMode.insertOrReplace,
          );
    });
  }

  NoteModel _mapNote(Note row) {
    return NoteModel(
      id: row.id,
      profileId: row.profileId,
      content: row.content,
      status: NoteStatus.fromValue(row.status),
      isLive: row.isLive,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  ProfileModel _mapProfile(Profile row) {
    return ProfileModel(
      id: row.id,
      name: row.name,
      themePreset: OdotThemePreset.fromId(row.themeId),
      createdAt: row.createdAt,
      showCheckboxes: row.showCheckboxes,
    );
  }

  TodoItemModel _mapTodoItem(TodoItem row) {
    return TodoItemModel(
      id: row.id,
      profileId: row.profileId,
      noteId: row.noteId,
      content: row.content,
      isCompleted: row.isCompleted,
      sortOrder: row.sortOrder,
      scheduledHour: row.scheduledHour,
      scheduledMinute: row.scheduledMinute,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
