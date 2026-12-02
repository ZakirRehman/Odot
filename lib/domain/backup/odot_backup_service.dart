import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/models/profile_model.dart';

/// Validated preview of an `.odot` backup file prior to transactional restore.
@immutable
class OdotBackupPreview {
  const OdotBackupPreview({
    required this.schemaVersion,
    required this.exportedAt,
    required this.profiles,
    required this.notes,
    required this.preferences,
    this.todos = const [],
  });

  final int schemaVersion;
  final DateTime exportedAt;
  final List<ProfileModel> profiles;
  final List<NoteModel> notes;
  final AppPreferencesModel? preferences;
  final List<TodoItemModel> todos;
}

/// Schema-versioned offline `.odot` JSON backup serializer & validator.
class OdotBackupService {
  const OdotBackupService(this._repository);

  static const String formatId = 'com.alldotstudios.odot.backup';
  static const int currentSchemaVersion = 2;

  final NoteRepository _repository;

  /// Canonical backup filename: `odot_backup_YYYYMMDD_HHmm.odot`.
  static String buildFileName([DateTime? timestamp]) {
    final stamp = DateFormat('yyyyMMdd_HHmm').format(timestamp ?? DateTime.now());
    return 'odot_backup_$stamp.odot';
  }

  Future<String> exportJson({DateTime? now}) async {
    final snapshot = await _repository.exportSnapshot();
    final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();

    final payload = <String, dynamic>{
      'format': formatId,
      'schemaVersion': currentSchemaVersion,
      'exportedAt': timestamp,
      'preferences': <String, dynamic>{
        'activeProfileId': snapshot.preferences.activeProfileId,
        'fontStyle': snapshot.preferences.fontStyle.id,
        'wallpaperPath': snapshot.preferences.wallpaperPath,
        'quickStartKeyboard': snapshot.preferences.quickStartKeyboard,
        'autoGoLiveOnVoice': snapshot.preferences.autoGoLiveOnVoice,
        'hasCompletedOnboarding': snapshot.preferences.hasCompletedOnboarding,
        'hasSeenSplash': snapshot.preferences.hasSeenSplash,
        'hapticsEnabled': snapshot.preferences.hapticsEnabled,
      },
      'profiles': snapshot.profiles
          .map(
            (p) => <String, dynamic>{
              'id': p.id,
              'name': p.name,
              'themeId': p.themePreset.id,
              'showCheckboxes': p.showCheckboxes,
              'createdAt': p.createdAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'notes': snapshot.notes
          .map(
            (n) => <String, dynamic>{
              'id': n.id,
              'profileId': n.profileId,
              'content': n.content,
              'status': n.status.value,
              'isLive': n.isLive,
              'createdAt': n.createdAt.toUtc().toIso8601String(),
              'updatedAt': n.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
      'todos': snapshot.todos
          .map(
            (t) => <String, dynamic>{
              'id': t.id,
              'profileId': t.profileId,
              'noteId': t.noteId,
              'content': t.content,
              'isCompleted': t.isCompleted,
              'sortOrder': t.sortOrder,
              'scheduledHour': t.scheduledHour,
              'scheduledMinute': t.scheduledMinute,
              'createdAt': t.createdAt.toUtc().toIso8601String(),
              'updatedAt': t.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  OdotBackupPreview parseAndValidate(String rawJson) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw const FormatException('Selected file is not valid JSON.');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup file must be a JSON object.');
    }

    if (decoded['format'] != formatId) {
      throw const FormatException(
        'Unrecognized backup format. Expected a valid .odot backup file.',
      );
    }

    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int || schemaVersion < 1 || schemaVersion > currentSchemaVersion) {
      throw const FormatException('Unsupported backup schema version.');
    }

    final rawExportedAt = decoded['exportedAt'];
    final exportedAt = rawExportedAt is String
        ? (DateTime.tryParse(rawExportedAt) ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();

    final rawProfiles = decoded['profiles'];
    final rawNotes = decoded['notes'];
    if (rawProfiles is! List || rawNotes is! List || rawProfiles.isEmpty) {
      throw const FormatException(
        'Backup file is missing required profiles or notes data.',
      );
    }

    final profiles = <ProfileModel>[];
    final profileIds = <int>{};
    for (final item in rawProfiles) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Invalid profile entry in backup.');
      }
      final id = item['id'];
      final name = item['name'];
      if (id is! int || name is! String || name.trim().isEmpty) {
        throw const FormatException('Profile entry missing valid id or name.');
      }
      final trimmedName = name.trim();
      final clampedName =
          trimmedName.length > 32 ? trimmedName.substring(0, 32) : trimmedName;
      profileIds.add(id);
      profiles.add(
        ProfileModel(
          id: id,
          name: clampedName,
          themePreset: OdotThemePreset.fromId(item['themeId'] as String?),
          createdAt: _parseDate(item['createdAt']),
          showCheckboxes: item['showCheckboxes'] == true,
        ),
      );
    }

    final notes = <NoteModel>[];
    for (final item in rawNotes) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Invalid note entry in backup.');
      }
      final id = item['id'];
      final profileId = item['profileId'];
      final content = item['content'];
      if (id is! int ||
          profileId is! int ||
          content is! String ||
          !profileIds.contains(profileId)) {
        throw const FormatException('Note entry references invalid profile or fields.');
      }
      notes.add(
        NoteModel(
          id: id,
          profileId: profileId,
          content: content,
          status: NoteStatus.fromValue(item['status'] as String? ?? 'active'),
          isLive: item['isLive'] == true,
          createdAt: _parseDate(item['createdAt']),
          updatedAt: _parseDate(item['updatedAt']),
        ),
      );
    }

    AppPreferencesModel? prefs;
    final rawPrefs = decoded['preferences'];
    if (rawPrefs is Map<String, dynamic>) {
      final rawActiveId = rawPrefs['activeProfileId'];
      final activeProfileId =
          rawActiveId is int && profileIds.contains(rawActiveId)
              ? rawActiveId
              : profiles.first.id;
      prefs = AppPreferencesModel(
        activeProfileId: activeProfileId,
        fontStyle: OdotFontStyle.fromId(rawPrefs['fontStyle'] as String?),
        wallpaperPath: rawPrefs['wallpaperPath'] as String?,
        quickStartKeyboard: rawPrefs['quickStartKeyboard'] as bool? ?? true,
        autoGoLiveOnVoice: rawPrefs['autoGoLiveOnVoice'] as bool? ?? false,
        hasCompletedOnboarding:
            rawPrefs['hasCompletedOnboarding'] as bool? ?? true,
        hasSeenSplash: rawPrefs['hasSeenSplash'] as bool? ?? true,
        hapticsEnabled: rawPrefs['hapticsEnabled'] as bool? ?? true,
      );
    }

    final todos = <TodoItemModel>[];
    final rawTodos = decoded['todos'];
    if (rawTodos is List) {
      for (final item in rawTodos) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id'];
        final profileId = item['profileId'];
        final content = item['content'];
        if (id is! int ||
            profileId is! int ||
            content is! String ||
            !profileIds.contains(profileId)) {
          continue;
        }
        todos.add(
          TodoItemModel(
            id: id,
            profileId: profileId,
            noteId: item['noteId'] is int ? item['noteId'] as int : null,
            content: content,
            isCompleted: item['isCompleted'] == true,
            sortOrder: item['sortOrder'] is int ? item['sortOrder'] as int : 0,
            scheduledHour:
                item['scheduledHour'] is int ? item['scheduledHour'] as int : null,
            scheduledMinute: item['scheduledMinute'] is int
                ? item['scheduledMinute'] as int
                : null,
            createdAt: _parseDate(item['createdAt']),
            updatedAt: _parseDate(item['updatedAt']),
          ),
        );
      }
    }

    return OdotBackupPreview(
      schemaVersion: schemaVersion,
      exportedAt: exportedAt,
      profiles: profiles,
      notes: notes,
      preferences: prefs,
      todos: todos,
    );
  }

  Future<OdotBackupPreview> restoreFromJson(String rawJson) async {
    final preview = parseAndValidate(rawJson);
    await _repository.importSnapshot(
      OdotBackupSnapshot(
        profiles: preview.profiles,
        notes: preview.notes,
        todos: preview.todos,
        preferences: preview.preferences ??
            AppPreferencesModel(
              activeProfileId: preview.profiles.first.id,
              fontStyle: OdotFontStyle.sans,
              hasCompletedOnboarding: true,
              hapticsEnabled: true,
            ),
      ),
    );
    return preview;
  }

  DateTime _parseDate(dynamic value) {
    if (value is String) {
      return DateTime.tryParse(value)?.toLocal() ?? DateTime.now();
    }
    return DateTime.now();
  }
}
