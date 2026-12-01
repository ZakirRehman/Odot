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
  });

  final List<ProfileModel> profiles;
  final List<NoteModel> notes;
  final AppPreferencesModel preferences;
}

/// Local repository contract enforcing the strict "one active note per
/// profile" domain constraint, archive/trash lifecycle, and local preferences.
abstract interface class NoteRepository {
  factory NoteRepository(AppDatabase db) = DriftNoteRepository;

  Future<void> initialize();
  Stream<List<ProfileModel>> watchProfiles();
  Stream<AppPreferencesModel> watchPreferences();
  Stream<NoteModel?> watchActiveNote(int profileId);
  Stream<Set<int>> watchLiveProfileIds();
  Stream<List<NoteModel>> watchHistoryNotes(
    int profileId, {
    String query = '',
    bool includeDeleted = true,
  });
  Future<NoteModel?> getActiveNote(int profileId);
  Future<NoteModel> upsertActiveNote(int profileId, String content);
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
  Future<void> updateProfileTheme(int profileId, OdotThemePreset preset);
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

  /// Creates or updates the single active note for [profileId].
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

      if (existing.isNotEmpty) {
        final primary = existing.first;
        // Guard against any duplicate active rows by archiving extras if empty/stale.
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
        final updated = await (_db.select(_db.notes)
              ..where((t) => t.id.equals(primary.id)))
            .getSingle();
        return _mapNote(updated);
      }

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
      final inserted = await (_db.select(_db.notes)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      return _mapNote(inserted);
    });
  }

  /// Removes active note row if its text is completely empty.
  @override
  Future<void> clearEmptyActiveNote(int profileId) async {
    final active = await getActiveNote(profileId);
    if (active != null && active.content.trim().isEmpty) {
      await (_db.delete(_db.notes)..where((t) => t.id.equals(active.id))).go();
    }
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
  Future<void> updateProfileTheme(int profileId, OdotThemePreset preset) async {
    await (_db.update(_db.profiles)..where((t) => t.id.equals(profileId)))
        .write(ProfilesCompanion(themeId: Value(preset.id)));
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
    );
  }

  @override
  Future<void> importSnapshot(OdotBackupSnapshot snapshot) async {
    await _db.transaction(() async {
      await _db.delete(_db.notes).go();
      await _db.delete(_db.profiles).go();

      for (final profile in snapshot.profiles) {
        await _db.into(_db.profiles).insert(
              ProfilesCompanion.insert(
                id: Value(profile.id),
                name: profile.name,
                themeId: Value(profile.themePreset.id),
                createdAt: Value(profile.createdAt),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      // Enforce at most one active note per profile on import as well.
      final seenActiveProfiles = <int>{};
      for (final note in snapshot.notes) {
        var status = note.status;
        var isLive = note.isLive;
        if (status == NoteStatus.active) {
          if (seenActiveProfiles.contains(note.profileId)) {
            status = NoteStatus.archived;
            isLive = false;
          } else {
            seenActiveProfiles.add(note.profileId);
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
    );
  }
}
