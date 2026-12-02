import 'dart:async';

import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/models/profile_model.dart';

/// Pure-Dart reactive [NoteRepository] for Web/Chrome preview where native
/// `dart:ffi` SQLite is unavailable.
class WebNoteRepository implements NoteRepository {
  WebNoteRepository() {
    _profiles.add(
      ProfileModel(
        id: 1,
        name: 'Personal',
        themePreset: OdotThemePreset.studioObsidian,
        createdAt: DateTime.now(),
      ),
    );
  }

  final List<ProfileModel> _profiles = [];
  final List<NoteModel> _notes = [];
  final List<TodoItemModel> _todos = [];
  AppPreferencesModel _prefs = const AppPreferencesModel(
    activeProfileId: 1,
    fontStyle: OdotFontStyle.sans,
  );
  int _nextProfileId = 2;
  int _nextNoteId = 1;
  int _nextTodoId = 1;

  final StreamController<void> _changes = StreamController<void>.broadcast();

  Stream<T> _reactive<T>(T Function() compute) {
    late StreamController<T> controller;
    StreamSubscription<void>? sub;
    controller = StreamController<T>(
      onListen: () {
        controller.add(compute());
        sub = _changes.stream.listen((_) {
          if (!controller.isClosed) {
            controller.add(compute());
          }
        });
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  void _notify() {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  @override
  Future<void> initialize() async {
    await purgeExpiredTrash();
  }

  @override
  Stream<List<ProfileModel>> watchProfiles() =>
      _reactive(() => List<ProfileModel>.unmodifiable(_profiles));

  @override
  Stream<AppPreferencesModel> watchPreferences() => _reactive(() => _prefs);

  @override
  Stream<NoteModel?> watchActiveNote(int profileId) =>
      _reactive(() => _findActive(profileId));

  List<TodoItemModel> _sortedTodos(int profileId) {
    final items = _todos.where((t) => t.profileId == profileId).toList()
      ..sort((a, b) {
        if (a.isCompleted != b.isCompleted) {
          return a.isCompleted ? 1 : -1;
        }
        final orderCmp = a.sortOrder.compareTo(b.sortOrder);
        return orderCmp != 0 ? orderCmp : a.id.compareTo(b.id);
      });
    return items;
  }

  @override
  Stream<List<TodoItemModel>> watchTodoItems(int profileId) =>
      _reactive(() => List<TodoItemModel>.unmodifiable(_sortedTodos(profileId)));

  @override
  Stream<Set<int>> watchLiveProfileIds() => _reactive(
        () => _notes
            .where((n) => n.status == NoteStatus.active && n.isLive)
            .map((n) => n.profileId)
            .toSet(),
      );

  @override
  Stream<List<NoteModel>> watchHistoryNotes(
    int profileId, {
    String query = '',
    bool includeDeleted = true,
  }) {
    return _reactive(() {
      final normalized = query.trim().toLowerCase();
      final matches = _notes.where((n) {
        if (n.profileId != profileId) return false;
        final isHistory = n.status == NoteStatus.archived ||
            (includeDeleted && n.status == NoteStatus.deleted);
        if (!isHistory) return false;
        if (normalized.isEmpty) return true;
        return n.content.toLowerCase().contains(normalized);
      }).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return matches;
    });
  }

  NoteModel? _findActive(int profileId) {
    final actives = _notes
        .where(
          (n) => n.profileId == profileId && n.status == NoteStatus.active,
        )
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return actives.isEmpty ? null : actives.first;
  }

  @override
  Future<NoteModel?> getActiveNote(int profileId) async =>
      _findActive(profileId);

  @override
  Future<List<TodoItemModel>> getTodoItems(int profileId) async =>
      List<TodoItemModel>.unmodifiable(_sortedTodos(profileId));

  @override
  Future<NoteModel> upsertActiveNote(int profileId, String content) async {
    final now = DateTime.now();
    final existing = _findActive(profileId);
    late final NoteModel saved;
    if (existing != null) {
      saved = existing.copyWith(content: content, updatedAt: now);
      final idx = _notes.indexWhere((n) => n.id == existing.id);
      _notes[idx] = saved;
    } else {
      saved = NoteModel(
        id: _nextNoteId++,
        profileId: profileId,
        content: content,
        status: NoteStatus.active,
        isLive: false,
        createdAt: now,
        updatedAt: now,
      );
      _notes.add(saved);
    }
    _syncTodosFromText(profileId, saved.id, content, now);
    _notify();
    return saved;
  }

  void _syncTodosFromText(
    int profileId,
    int noteId,
    String content,
    DateTime now,
  ) {
    final existingByText = <String, List<TodoItemModel>>{};
    for (final todo in _todos.where((t) => t.profileId == profileId)) {
      final key = todo.content.trim();
      if (key.isEmpty) continue;
      existingByText.putIfAbsent(key, () => []).add(todo);
    }
    _todos.removeWhere((t) => t.profileId == profileId);

    final lines = content
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList(growable: false);
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final matches = existingByText[line];
      final preserved =
          (matches != null && matches.isNotEmpty) ? matches.removeAt(0) : null;
      _todos.add(
        TodoItemModel(
          id: _nextTodoId++,
          profileId: profileId,
          noteId: noteId,
          content: line,
          isCompleted: preserved?.isCompleted ?? false,
          sortOrder: i,
          scheduledHour: preserved?.scheduledHour,
          scheduledMinute: preserved?.scheduledMinute,
          createdAt: preserved?.createdAt ?? now,
          updatedAt: now,
        ),
      );
    }
  }

  NoteModel? _syncActiveNoteFromTodos(int profileId) {
    final now = DateTime.now();
    final sorted = _sortedTodos(profileId);
    final joined = sorted
        .map((t) => t.content.trim())
        .where((text) => text.isNotEmpty)
        .join('\n');
    final existing = _findActive(profileId);
    if (joined.isEmpty) {
      if (existing != null) {
        _notes.removeWhere((n) => n.id == existing.id);
      }
      return null;
    }
    if (existing != null) {
      final updated = existing.copyWith(content: joined, updatedAt: now);
      final idx = _notes.indexWhere((n) => n.id == existing.id);
      _notes[idx] = updated;
      return updated;
    }
    final created = NoteModel(
      id: _nextNoteId++,
      profileId: profileId,
      content: joined,
      status: NoteStatus.active,
      isLive: false,
      createdAt: now,
      updatedAt: now,
    );
    _notes.add(created);
    return created;
  }

  @override
  Future<TodoItemModel> addTodoItem(
    int profileId,
    String content, {
    bool isCompleted = false,
  }) async {
    final now = DateTime.now();
    final existing = _todos.where((t) => t.profileId == profileId);
    final maxOrder = existing.isEmpty
        ? -1
        : existing.map((t) => t.sortOrder).reduce((a, b) => a > b ? a : b);
    final created = TodoItemModel(
      id: _nextTodoId++,
      profileId: profileId,
      noteId: _findActive(profileId)?.id,
      content: content,
      isCompleted: isCompleted,
      sortOrder: maxOrder + 1,
      createdAt: now,
      updatedAt: now,
    );
    _todos.add(created);
    _syncActiveNoteFromTodos(profileId);
    _notify();
    return created;
  }

  @override
  Future<void> updateTodoItemContent(int todoId, String content) async {
    final idx = _todos.indexWhere((t) => t.id == todoId);
    if (idx == -1) return;
    final updated = _todos[idx].copyWith(
      content: content,
      updatedAt: DateTime.now(),
    );
    _todos[idx] = updated;
    _syncActiveNoteFromTodos(updated.profileId);
    _notify();
  }

  @override
  Future<TodoItemModel?> setTodoScheduledTime(
    int todoId, {
    int? hour,
    int? minute,
  }) async {
    final idx = _todos.indexWhere((t) => t.id == todoId);
    if (idx == -1) return null;
    final updated = _todos[idx].copyWith(
      scheduledHour: hour,
      scheduledMinute: minute,
      clearScheduledTime: hour == null || minute == null,
      updatedAt: DateTime.now(),
    );
    _todos[idx] = updated;
    _syncActiveNoteFromTodos(updated.profileId);
    _notify();
    return updated;
  }

  @override
  Future<TodoItemModel?> setTodoCompleted(int todoId, bool isCompleted) async {
    final idx = _todos.indexWhere((t) => t.id == todoId);
    if (idx == -1) return null;
    final updated = _todos[idx].copyWith(
      isCompleted: isCompleted,
      updatedAt: DateTime.now(),
    );
    _todos[idx] = updated;
    _syncActiveNoteFromTodos(updated.profileId);
    _notify();
    return updated;
  }

  @override
  Future<TodoItemModel?> toggleTodoItem(int todoId) async {
    final idx = _todos.indexWhere((t) => t.id == todoId);
    if (idx == -1) return null;
    final updated = _todos[idx].copyWith(
      isCompleted: !_todos[idx].isCompleted,
      updatedAt: DateTime.now(),
    );
    _todos[idx] = updated;
    _syncActiveNoteFromTodos(updated.profileId);
    _notify();
    return updated;
  }

  @override
  Future<List<TodoItemModel>> getAllScheduledTodos() async {
    return _todos
        .where((t) => !t.isCompleted && t.hasScheduledTime)
        .toList(growable: false);
  }

  @override
  Future<void> deleteTodoItem(int todoId) async {
    final idx = _todos.indexWhere((t) => t.id == todoId);
    if (idx == -1) return;
    final profileId = _todos[idx].profileId;
    _todos.removeAt(idx);
    _syncActiveNoteFromTodos(profileId);
    _notify();
  }

  @override
  Future<void> pruneEmptyTodoItems(int profileId) async {
    _todos.removeWhere(
      (t) => t.profileId == profileId && t.content.trim().isEmpty,
    );
    _syncActiveNoteFromTodos(profileId);
    _notify();
  }

  @override
  Future<void> clearActiveTodos(int profileId) async {
    _todos.removeWhere((t) => t.profileId == profileId);
    _notes.removeWhere(
      (n) => n.profileId == profileId && n.status == NoteStatus.active,
    );
    _notify();
  }

  @override
  Future<void> clearEmptyActiveNote(int profileId) async {
    final active = _findActive(profileId);
    if (active != null && active.content.trim().isEmpty) {
      _notes.removeWhere((n) => n.id == active.id);
    }
    final profileTodos = _todos.where((t) => t.profileId == profileId);
    if (profileTodos.every((t) => t.content.trim().isEmpty)) {
      _todos.removeWhere((t) => t.profileId == profileId);
    }
    _notify();
  }

  @override
  Future<NoteModel?> setActiveLive(int profileId, bool isLive) async {
    final active = _findActive(profileId);
    if (active == null || active.content.trim().isEmpty) return null;
    final updated = active.copyWith(isLive: isLive, updatedAt: DateTime.now());
    final idx = _notes.indexWhere((n) => n.id == active.id);
    _notes[idx] = updated;
    _notify();
    return updated;
  }

  @override
  Future<NoteModel?> archiveActiveNote(int profileId) async =>
      _transitionActiveNote(profileId, NoteStatus.archived);

  @override
  Future<NoteModel?> trashActiveNote(int profileId) async =>
      _transitionActiveNote(profileId, NoteStatus.deleted);

  Future<NoteModel?> _transitionActiveNote(
    int profileId,
    NoteStatus targetStatus,
  ) async {
    final active = _findActive(profileId);
    if (active == null) return null;
    if (active.content.trim().isEmpty) {
      _notes.removeWhere((n) => n.id == active.id);
      _notify();
      return null;
    }
    final updated = active.copyWith(
      status: targetStatus,
      isLive: false,
      updatedAt: DateTime.now(),
    );
    final idx = _notes.indexWhere((n) => n.id == active.id);
    _notes[idx] = updated;
    _todos.removeWhere((t) => t.profileId == profileId);
    _notify();
    return updated;
  }

  @override
  Future<NoteModel?> restoreNote(int noteId) async {
    final targetIdx = _notes.indexWhere((n) => n.id == noteId);
    if (targetIdx == -1) return null;
    final target = _notes[targetIdx];
    final now = DateTime.now();

    final current = _findActive(target.profileId);
    if (current != null && current.id != target.id) {
      if (current.hasText) {
        final curIdx = _notes.indexWhere((n) => n.id == current.id);
        _notes[curIdx] = current.copyWith(
          status: NoteStatus.archived,
          isLive: false,
          updatedAt: now,
        );
      } else {
        _notes.removeWhere((n) => n.id == current.id);
      }
    }

    final restored = target.copyWith(
      status: NoteStatus.active,
      isLive: false,
      updatedAt: now,
    );
    final refreshedIdx = _notes.indexWhere((n) => n.id == noteId);
    _notes[refreshedIdx] = restored;
    _syncTodosFromText(target.profileId, target.id, restored.content, now);
    _notify();
    return restored;
  }

  @override
  Future<void> deleteNotePermanently(int noteId) async {
    _notes.removeWhere((n) => n.id == noteId);
    _notify();
  }

  @override
  Future<int> purgeExpiredTrash({
    Duration retention = const Duration(days: 7),
  }) async {
    final cutoff = DateTime.now().subtract(retention);
    final before = _notes.length;
    _notes.removeWhere(
      (n) => n.status == NoteStatus.deleted && n.updatedAt.isBefore(cutoff),
    );
    final removed = before - _notes.length;
    if (removed > 0) _notify();
    return removed;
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
    final created = ProfileModel(
      id: _nextProfileId++,
      name: trimmed,
      themePreset: themePreset,
      createdAt: DateTime.now(),
    );
    _profiles.add(created);
    _prefs = _prefs.copyWith(activeProfileId: created.id);
    _notify();
    return created;
  }

  @override
  Future<void> setActiveProfile(int profileId) async {
    _prefs = _prefs.copyWith(activeProfileId: profileId);
    _notify();
  }

  @override
  Future<void> renameProfile(int profileId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 32) {
      throw ArgumentError('Profile name must be 1–32 characters.');
    }
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      _profiles[idx] = _profiles[idx].copyWith(name: trimmed);
      _notify();
    }
  }

  @override
  Future<void> updateProfileTheme(int profileId, OdotThemePreset preset) async {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      _profiles[idx] = _profiles[idx].copyWith(themePreset: preset);
      _notify();
    }
  }

  @override
  Future<void> updateProfileShowCheckboxes(
    int profileId,
    bool showCheckboxes,
  ) async {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      _profiles[idx] = _profiles[idx].copyWith(showCheckboxes: showCheckboxes);
      _notify();
    }
  }

  @override
  Future<DeletedProfileSnapshot?> deleteProfile(int profileId) async {
    if (_profiles.length <= 1) return null;
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx == -1) return null;

    final target = _profiles[idx];
    final profileNotes =
        _notes.where((n) => n.profileId == profileId).toList(growable: false);
    final profileTodos =
        _todos.where((t) => t.profileId == profileId).toList(growable: false);
    final wasActive = _prefs.activeProfileId == profileId;

    _profiles.removeAt(idx);
    _notes.removeWhere((n) => n.profileId == profileId);
    _todos.removeWhere((t) => t.profileId == profileId);

    final next = _profiles[idx < _profiles.length ? idx : 0];
    if (wasActive) {
      _prefs = _prefs.copyWith(activeProfileId: next.id);
    }
    _notify();
    return DeletedProfileSnapshot(
      profile: target,
      notes: profileNotes,
      todos: profileTodos,
      wasActive: wasActive,
      nextProfile: next,
    );
  }

  @override
  Future<ProfileModel?> restoreDeletedProfile(
    DeletedProfileSnapshot snapshot,
  ) async {
    _profiles
      ..removeWhere((p) => p.id == snapshot.profile.id)
      ..add(snapshot.profile)
      ..sort((a, b) => a.id.compareTo(b.id));
    _notes.addAll(snapshot.notes);
    _todos.addAll(snapshot.todos);
    if (snapshot.wasActive) {
      _prefs = _prefs.copyWith(activeProfileId: snapshot.profile.id);
    }
    _notify();
    return snapshot.profile;
  }

  @override
  Future<void> updateFontStyle(OdotFontStyle fontStyle) async {
    _prefs = _prefs.copyWith(fontStyle: fontStyle);
    _notify();
  }

  @override
  Future<void> updateWallpaperPath(String? path) async {
    _prefs = _prefs.copyWith(
      wallpaperPath: path,
      clearWallpaperPath: path == null,
    );
    _notify();
  }

  @override
  Future<void> updateQuickStartKeyboard(bool enabled) async {
    _prefs = _prefs.copyWith(quickStartKeyboard: enabled);
    _notify();
  }

  @override
  Future<void> updateAutoGoLiveOnVoice(bool enabled) async {
    _prefs = _prefs.copyWith(autoGoLiveOnVoice: enabled);
    _notify();
  }

  @override
  Future<void> updateHasCompletedOnboarding(bool completed) async {
    _prefs = _prefs.copyWith(hasCompletedOnboarding: completed);
    _notify();
  }

  @override
  Future<void> updateHasSeenSplash(bool seen) async {
    _prefs = _prefs.copyWith(hasSeenSplash: seen);
    _notify();
  }

  @override
  Future<void> updateHapticsEnabled(bool enabled) async {
    _prefs = _prefs.copyWith(hapticsEnabled: enabled);
    _notify();
  }

  @override
  Future<AppPreferencesModel> getPreferences() async => _prefs;

  @override
  Future<OdotBackupSnapshot> exportSnapshot() async {
    return OdotBackupSnapshot(
      profiles: List<ProfileModel>.unmodifiable(_profiles),
      notes: List<NoteModel>.unmodifiable(_notes),
      preferences: _prefs,
      todos: List<TodoItemModel>.unmodifiable(_todos),
    );
  }

  @override
  Future<void> importSnapshot(OdotBackupSnapshot snapshot) async {
    _profiles
      ..clear()
      ..addAll(snapshot.profiles);
    _notes
      ..clear()
      ..addAll(snapshot.notes);
    _todos.clear();
    if (snapshot.todos.isNotEmpty) {
      _todos.addAll(snapshot.todos);
    } else {
      for (final note
          in _notes.where((n) => n.status == NoteStatus.active)) {
        _syncTodosFromText(note.profileId, note.id, note.content, note.updatedAt);
      }
    }
    _prefs = snapshot.preferences;
    _nextProfileId = (_profiles.isEmpty
            ? 1
            : _profiles.map((p) => p.id).reduce((a, b) => a > b ? a : b)) +
        1;
    _nextNoteId = (_notes.isEmpty
            ? 0
            : _notes.map((n) => n.id).reduce((a, b) => a > b ? a : b)) +
        1;
    _nextTodoId = (_todos.isEmpty
            ? 0
            : _todos.map((t) => t.id).reduce((a, b) => a > b ? a : b)) +
        1;
    _notify();
  }

  void dispose() {
    _changes.close();
  }
}
