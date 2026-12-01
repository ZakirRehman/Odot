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
  AppPreferencesModel _prefs = const AppPreferencesModel(
    activeProfileId: 1,
    fontStyle: OdotFontStyle.sans,
  );
  int _nextProfileId = 2;
  int _nextNoteId = 1;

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
  Future<NoteModel> upsertActiveNote(int profileId, String content) async {
    final now = DateTime.now();
    final existing = _findActive(profileId);
    if (existing != null) {
      final updated = existing.copyWith(content: content, updatedAt: now);
      final idx = _notes.indexWhere((n) => n.id == existing.id);
      _notes[idx] = updated;
      _notify();
      return updated;
    }

    final created = NoteModel(
      id: _nextNoteId++,
      profileId: profileId,
      content: content,
      status: NoteStatus.active,
      isLive: false,
      createdAt: now,
      updatedAt: now,
    );
    _notes.add(created);
    _notify();
    return created;
  }

  @override
  Future<void> clearEmptyActiveNote(int profileId) async {
    final active = _findActive(profileId);
    if (active != null && active.content.trim().isEmpty) {
      _notes.removeWhere((n) => n.id == active.id);
      _notify();
    }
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
  Future<void> updateProfileTheme(int profileId, OdotThemePreset preset) async {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      _profiles[idx] = _profiles[idx].copyWith(themePreset: preset);
      _notify();
    }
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
    _prefs = snapshot.preferences;
    _nextProfileId = (_profiles.isEmpty
            ? 1
            : _profiles.map((p) => p.id).reduce((a, b) => a > b ? a : b)) +
        1;
    _nextNoteId = (_notes.isEmpty
            ? 0
            : _notes.map((n) => n.id).reduce((a, b) => a > b ? a : b)) +
        1;
    _notify();
  }

  void dispose() {
    _changes.close();
  }
}
