import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/backup/odot_backup_service.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/models/profile_model.dart';
import 'package:odot/domain/voice/logic_cleaner.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

/// Most recent Lock Screen / Live Surface bridge outcome (used to surface
/// permission-denied prompts with an Open Settings shortcut).
final liveSurfaceOutcomeProvider =
    StateProvider<LiveSurfaceOutcome?>((ref) => null);

/// Most recently deleted profile awaiting optional 4-second Undo restore.
final pendingDeletedProfileProvider =
    StateProvider<DeletedProfileSnapshot?>((ref) => null);

/// Watches the single active note for the currently selected profile.
final activeNoteStreamProvider = StreamProvider<NoteModel?>((ref) {
  final profile = ref.watch(activeProfileProvider);
  return ref.watch(noteRepositoryProvider).watchActiveNote(profile.id);
});

/// Watches the ordered todo items for the currently selected profile.
final activeTodoItemsStreamProvider = StreamProvider<List<TodoItemModel>>((ref) {
  final profile = ref.watch(activeProfileProvider);
  return ref.watch(noteRepositoryProvider).watchTodoItems(profile.id);
});

/// Watches profile IDs that currently have an active `● Live` note.
final liveProfileIdsStreamProvider = StreamProvider<Set<int>>((ref) {
  return ref.watch(noteRepositoryProvider).watchLiveProfileIds();
});

/// Search query for filtering archived/soft-deleted history notes.
final historySearchQueryProvider = StateProvider<String>((ref) => '');

/// Whether soft-deleted notes (7-day retention) are shown alongside archived ones.
final showTrashInArchiveProvider = StateProvider<bool>((ref) => true);

/// Watches archived/trashed history notes for the active profile.
final historyNotesStreamProvider = StreamProvider<List<NoteModel>>((ref) {
  final profile = ref.watch(activeProfileProvider);
  final query = ref.watch(historySearchQueryProvider);
  final includeDeleted = ref.watch(showTrashInArchiveProvider);
  return ref.watch(noteRepositoryProvider).watchHistoryNotes(
        profile.id,
        query: query,
        includeDeleted: includeDeleted,
      );
});

/// Coordinates single-card note mutations with Lock Screen and Home Widget bridges.
final noteActionsProvider = Provider<NoteActionsController>((ref) {
  return NoteActionsController(ref);
});

class NoteActionsController {
  NoteActionsController(this._ref);

  final Ref _ref;
  Future<void> _pendingChain = Future<void>.value();

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _pendingChain = _pendingChain.then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<NoteModel?> saveDraft(String rawContent) =>
      _enqueue(() => _saveDraftLocked(rawContent));

  Future<NoteModel?> _saveDraftLocked(String rawContent) async {
    final repo = _ref.read(noteRepositoryProvider);
    final profile = _ref.read(activeProfileProvider);
    final theme = profile.themePreset;
    final font = _ref.read(fontStyleProvider);
    final widgetService = _ref.read(homeWidgetServiceProvider);
    final lockService = _ref.read(lockScreenServiceProvider);

    if (rawContent.trim().isEmpty) {
      await repo.clearEmptyActiveNote(profile.id);
      await lockService.endLive();
      await widgetService.syncActiveNote(
        note: null,
        profileName: profile.name,
        themePreset: theme,
        fontStyle: font,
      );
      return null;
    }

    final saved = await repo.upsertActiveNote(profile.id, rawContent);
    if (saved.isLive) {
      await lockService.startOrUpdateLive(
        saved,
        profileName: profile.name,
        themeId: theme.id,
      );
    }
    await widgetService.syncActiveNote(
      note: saved,
      profileName: profile.name,
      themePreset: theme,
      fontStyle: font,
    );
    return saved;
  }

  Future<NoteModel?> commitNote(String rawContent) => _enqueue(() async {
        final trimmed = rawContent.trim();
        if (trimmed.isEmpty) {
          await _saveDraftLocked('');
          return null;
        }
        return _saveDraftLocked(rawContent);
      });

  Future<NoteModel?> toggleLive() => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        final current = await repo.getActiveNote(profile.id);
        if (current == null || !current.hasText) return null;

        final nextLive = !current.isLive;
        var updated = await repo.setActiveLive(profile.id, nextLive);
        if (updated == null) return null;

        final todos = await repo.getTodoItems(profile.id);
        final formattedNote = _formatNoteForExternalSurfaces(
              active: updated,
              todos: todos,
              showCheckboxes: profile.showCheckboxes,
            ) ??
            updated;

        final lockService = _ref.read(lockScreenServiceProvider);
        if (updated.isLive) {
          final outcome = await lockService.startOrUpdateLive(
            formattedNote,
            profileName: profile.name,
            themeId: profile.themePreset.id,
            requestPermission: true,
          );
          _ref.read(liveSurfaceOutcomeProvider.notifier).state = outcome;
          if (outcome.isPermissionDenied) {
            updated = await repo.setActiveLive(profile.id, false) ?? updated;
          } else {
            await _armScheduledTodosForProfile(profile, todos);
          }
        } else {
          _ref.read(liveSurfaceOutcomeProvider.notifier).state = null;
          await lockService.endLive();
        }

        final finalPayload = _formatNoteForExternalSurfaces(
              active: updated,
              todos: todos,
              showCheckboxes: profile.showCheckboxes,
            ) ??
            updated;
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: finalPayload,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
        return updated;
      });

  Future<void> stopLiveFromNotification() => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profiles =
            _ref.read(profilesStreamProvider).valueOrNull ?? const [];
        final activeProfile = _ref.read(activeProfileProvider);

        final targetIds = {
          activeProfile.id,
          ...profiles.map((p) => p.id),
        };
        for (final id in targetIds) {
          final note = await repo.getActiveNote(id);
          if (note != null && note.isLive) {
            await repo.setActiveLive(id, false);
          }
        }

        await _ref.read(lockScreenServiceProvider).endLive();
        _ref.read(liveSurfaceOutcomeProvider.notifier).state = null;

        final refreshedActive = await repo.getActiveNote(activeProfile.id);
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: refreshedActive,
              profileName: activeProfile.name,
              themePreset: activeProfile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
      });

  Future<void> archiveActiveNote() => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        final todos = await repo.getTodoItems(profile.id);
        await repo.archiveActiveNote(profile.id);
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
        final scheduledIds = todos
            .where((t) => t.hasScheduledTime)
            .map((t) => t.id)
            .toList(growable: false);
        if (scheduledIds.isNotEmpty) {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotifications(scheduledIds);
        }
      });

  Future<void> trashActiveNote() => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        final todos = await repo.getTodoItems(profile.id);
        await repo.trashActiveNote(profile.id);
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
        final scheduledIds = todos
            .where((t) => t.hasScheduledTime)
            .map((t) => t.id)
            .toList(growable: false);
        if (scheduledIds.isNotEmpty) {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotifications(scheduledIds);
        }
      });

  Future<NoteModel?> restoreNote(int noteId) => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final restored = await repo.restoreNote(noteId);
        if (restored == null) return null;
        await _ref.read(lockScreenServiceProvider).endLive();
        final profile = _ref.read(activeProfileProvider);
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: restored,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
        return restored;
      });

  Future<void> deletePermanently(int noteId) => _enqueue(() async {
        await _ref.read(noteRepositoryProvider).deleteNotePermanently(noteId);
      });

  Future<void> switchProfile(int profileId) => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        await repo.setActiveProfile(profileId);
        final profiles = _ref.read(profilesStreamProvider).valueOrNull ?? const [];
        final nextProfile =
            profiles.where((p) => p.id == profileId).firstOrNull ??
                ProfileModel(
                  id: profileId,
                  name: 'Personal',
                  themePreset: OdotThemePreset.studioObsidian,
                  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
                );
        await _syncExternalSurfacesForProfile(nextProfile);
      });

  NoteModel? _formatNoteForExternalSurfaces({
    required NoteModel? active,
    required List<TodoItemModel> todos,
    required bool showCheckboxes,
  }) {
    if (active == null) return null;
    if (todos.isEmpty) return active;
    final hasAnyScheduledTime = todos.any((t) => t.hasScheduledTime);
    final lines = todos.where((t) => t.content.trim().isNotEmpty).map((t) {
      final text = t.content.trim();
      final timeSuffix = t.formattedScheduledTime != null
          ? ' — ${t.formattedScheduledTime}'
          : '';
      if (showCheckboxes && t.isCompleted) {
        return '✓ $text$timeSuffix';
      }
      if (hasAnyScheduledTime) {
        return '• $text$timeSuffix';
      }
      return text;
    }).toList(growable: false);
    if (lines.isEmpty) return active;
    return active.copyWith(content: lines.join('\n'));
  }

  Future<void> _syncTodoSchedule(
    TodoItemModel todo,
    ProfileModel profile,
  ) async {
    final scheduler = _ref.read(todoSchedulerBridgeProvider);
    if (!todo.isCompleted &&
        todo.hasScheduledTime &&
        todo.content.trim().isNotEmpty) {
      await scheduler.scheduleTodoNotification(
        todoId: todo.id,
        profileName: profile.name,
        todoTitle: todo.content.trim(),
        hour: todo.scheduledHour!,
        minute: todo.scheduledMinute!,
        formattedTime: todo.formattedScheduledTime!,
      );
    } else {
      await scheduler.cancelTodoNotification(todo.id);
    }
  }

  Future<void> _armScheduledTodosForProfile(
    ProfileModel profile,
    List<TodoItemModel> todos,
  ) async {
    for (final todo in todos) {
      if (!todo.isCompleted &&
          todo.hasScheduledTime &&
          todo.content.trim().isNotEmpty) {
        await _syncTodoSchedule(todo, profile);
      }
    }
  }

  Future<void> _syncExternalSurfacesForProfile(ProfileModel profile) async {
    final repo = _ref.read(noteRepositoryProvider);
    final active = await repo.getActiveNote(profile.id);
    final todos = await repo.getTodoItems(profile.id);
    final syncedNote = _formatNoteForExternalSurfaces(
      active: active,
      todos: todos,
      showCheckboxes: profile.showCheckboxes,
    );
    final lockService = _ref.read(lockScreenServiceProvider);
    if (syncedNote != null && syncedNote.isLive) {
      await lockService.startOrUpdateLive(
        syncedNote,
        profileName: profile.name,
        themeId: profile.themePreset.id,
      );
    } else {
      await lockService.endLive();
    }
    await _ref.read(homeWidgetServiceProvider).syncActiveNote(
          note: syncedNote,
          profileName: profile.name,
          themePreset: profile.themePreset,
          fontStyle: _ref.read(fontStyleProvider),
        );
  }

  Future<TodoItemModel> addTodoItem(
    String content, {
    int? profileId,
    bool isCompleted = false,
  }) =>
      _enqueue(() async {
        final targetProfile = _resolveProfile(profileId);
        final created = await _ref.read(noteRepositoryProvider).addTodoItem(
              targetProfile.id,
              content,
              isCompleted: isCompleted,
            );
        await _syncExternalSurfacesForProfile(targetProfile);
        return created;
      });

  Future<void> updateTodoItemContent(int todoId, String content) =>
      _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        await repo.updateTodoItemContent(todoId, content);
        final profile = _ref.read(activeProfileProvider);
        final todos = await repo.getTodoItems(profile.id);
        final updated = todos.where((t) => t.id == todoId).firstOrNull;
        if (updated != null && updated.hasScheduledTime) {
          await _syncTodoSchedule(updated, profile);
        }
        await _syncExternalSurfacesForProfile(profile);
      });

  Future<TodoItemModel?> setTodoScheduledTime(
    int todoId, {
    int? hour,
    int? minute,
  }) =>
      _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final updated = await repo.setTodoScheduledTime(
          todoId,
          hour: hour,
          minute: minute,
        );
        if (updated == null) return null;
        final profile = _resolveProfile(updated.profileId);
        await _syncTodoSchedule(updated, profile);
        await _syncExternalSurfacesForProfile(profile);
        return updated;
      });

  Future<TodoItemModel?> toggleTodoCompleted(int todoId) => _enqueue(() async {
        final updated =
            await _ref.read(noteRepositoryProvider).toggleTodoItem(todoId);
        if (updated != null) {
          final profile = _resolveProfile(updated.profileId);
          await _syncExternalSurfacesForProfile(profile);
          if (updated.hasScheduledTime) {
            await _syncTodoSchedule(updated, profile);
          }
        }
        return updated;
      });

  Future<TodoItemModel?> markTodoDoneFromNotification(int todoId) =>
      _enqueue(() async {
        final updated = await _ref
            .read(noteRepositoryProvider)
            .setTodoCompleted(todoId, true);
        if (updated != null) {
          final profile = _resolveProfile(updated.profileId);
          await _syncExternalSurfacesForProfile(profile);
          if (updated.hasScheduledTime) {
            await _syncTodoSchedule(updated, profile);
          }
        } else {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotification(todoId);
        }
        return updated;
      });

  Future<void> deleteTodoItem(int todoId) => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        final existingTodos = await repo.getTodoItems(profile.id);
        final hadScheduledTime = existingTodos
            .where((t) => t.id == todoId)
            .any((t) => t.hasScheduledTime);
        await repo.deleteTodoItem(todoId);
        await _syncExternalSurfacesForProfile(profile);
        if (hadScheduledTime) {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotification(todoId);
        }
      });

  Future<void> pruneEmptyTodoItems({int? profileId}) => _enqueue(() async {
        final targetProfile = _resolveProfile(profileId);
        await _ref
            .read(noteRepositoryProvider)
            .pruneEmptyTodoItems(targetProfile.id);
        await _syncExternalSurfacesForProfile(targetProfile);
      });

  Future<void> clearActiveTodos({int? profileId}) => _enqueue(() async {
        final targetProfile = _resolveProfile(profileId);
        final repo = _ref.read(noteRepositoryProvider);
        final todos = await repo.getTodoItems(targetProfile.id);
        await repo.clearActiveTodos(targetProfile.id);
        await _syncExternalSurfacesForProfile(targetProfile);
        final scheduledIds = todos
            .where((t) => t.hasScheduledTime)
            .map((t) => t.id)
            .toList(growable: false);
        if (scheduledIds.isNotEmpty) {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotifications(scheduledIds);
        }
      });

  Future<void> renameProfile(int profileId, String name) => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        await repo.renameProfile(profileId, name);
        final updatedProfile =
            _resolveProfile(profileId).copyWith(name: name.trim());
        final todos = await repo.getTodoItems(profileId);
        await _armScheduledTodosForProfile(updatedProfile, todos);
        final activeProfile = _ref.read(activeProfileProvider);
        if (activeProfile.id == profileId) {
          await _syncExternalSurfacesForProfile(updatedProfile);
        }
      });

  Future<void> setProfileShowCheckboxes(int profileId, bool showCheckboxes) =>
      _enqueue(() async {
        await _ref
            .read(noteRepositoryProvider)
            .updateProfileShowCheckboxes(profileId, showCheckboxes);
        final activeProfile = _ref.read(activeProfileProvider);
        if (activeProfile.id == profileId) {
          await _syncExternalSurfacesForProfile(
            activeProfile.copyWith(showCheckboxes: showCheckboxes),
          );
        }
      });

  Future<DeletedProfileSnapshot?> deleteProfile(int profileId) =>
      _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final snapshot = await repo.deleteProfile(profileId);
        if (snapshot == null) return null;
        final ProfileModel nextProfile =
            snapshot.nextProfile ?? _ref.read(activeProfileProvider);
        await _syncExternalSurfacesForProfile(nextProfile);
        final scheduledIds = snapshot.todos
            .where((t) => t.hasScheduledTime)
            .map((t) => t.id)
            .toList(growable: false);
        if (scheduledIds.isNotEmpty) {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotifications(scheduledIds);
        }
        return snapshot;
      });

  Future<ProfileModel?> restoreDeletedProfile(
    DeletedProfileSnapshot snapshot,
  ) =>
      _enqueue(() async {
        final restored = await _ref
            .read(noteRepositoryProvider)
            .restoreDeletedProfile(snapshot);
        if (restored != null) {
          await _armScheduledTodosForProfile(restored, snapshot.todos);
          await _syncExternalSurfacesForProfile(restored);
        }
        return restored;
      });

  ProfileModel _resolveProfile(int? profileId) {
    final active = _ref.read(activeProfileProvider);
    if (profileId == null || profileId == active.id) return active;
    final profiles = _ref.read(profilesStreamProvider).valueOrNull ?? const [];
    return profiles.firstWhere(
      (p) => p.id == profileId,
      orElse: () => active,
    );
  }

  Future<void> createProfile(String name) => _enqueue(() async {
        final currentPreset = _ref.read(activeThemePresetProvider);
        final created = await _ref.read(noteRepositoryProvider).createProfile(
              name,
              themePreset: currentPreset,
            );
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
              profileName: created.name,
              themePreset: currentPreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
      });

  Future<void> setThemePreset(OdotThemePreset preset) =>
      _enqueue(() => _setThemePresetLocked(preset));

  Future<void> setThemePresetForProfile(
    int profileId,
    OdotThemePreset preset,
  ) =>
      _enqueue(() async {
        await _ref
            .read(noteRepositoryProvider)
            .updateProfileTheme(profileId, preset);
        final activeProfile = _ref.read(activeProfileProvider);
        if (activeProfile.id == profileId) {
          await _syncExternalSurfacesForProfile(
            activeProfile.copyWith(themePreset: preset),
          );
        }
      });

  Future<void> _setThemePresetLocked(OdotThemePreset preset) async {
    final profile = _ref.read(activeProfileProvider);
    await _ref.read(noteRepositoryProvider).updateProfileTheme(
          profile.id,
          preset,
        );
    final active = await _ref.read(noteRepositoryProvider).getActiveNote(profile.id);
    if (active != null && active.isLive) {
      await _ref.read(lockScreenServiceProvider).startOrUpdateLive(
            active,
            profileName: profile.name,
            themeId: preset.id,
          );
    }
    await _ref.read(homeWidgetServiceProvider).syncActiveNote(
          note: active,
          profileName: profile.name,
          themePreset: preset,
          fontStyle: _ref.read(fontStyleProvider),
        );
  }

  Future<void> setFontStyle(OdotFontStyle fontStyle) => _enqueue(() async {
        await _ref.read(noteRepositoryProvider).updateFontStyle(fontStyle);
        final profile = _ref.read(activeProfileProvider);
        final active =
            await _ref.read(noteRepositoryProvider).getActiveNote(profile.id);
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: active,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: fontStyle,
            );
      });

  Future<void> setWallpaperPath(String? path) => _enqueue(() async {
        await _ref.read(noteRepositoryProvider).updateWallpaperPath(path);
        await _setThemePresetLocked(OdotThemePreset.wallpaperGlass);
      });

  Future<void> setAutoGoLiveOnVoice(bool enabled) => _enqueue(() async {
        await _ref.read(noteRepositoryProvider).updateAutoGoLiveOnVoice(enabled);
      });

  Future<void> setHasCompletedOnboarding(bool completed) => _enqueue(() async {
        await _ref
            .read(noteRepositoryProvider)
            .updateHasCompletedOnboarding(completed);
      });

  Future<void> setHasSeenSplash(bool seen) => _enqueue(() async {
        await _ref.read(noteRepositoryProvider).updateHasSeenSplash(seen);
      });

  Future<void> setHapticsEnabled(bool enabled) => _enqueue(() async {
        await _ref.read(noteRepositoryProvider).updateHapticsEnabled(enabled);
      });

  Future<String> exportBackupAndShare() async {
    final backupService = _ref.read(backupServiceProvider);
    final bridge = _ref.read(backupBridgeServiceProvider);
    final jsonContent = await backupService.exportJson();
    final fileName = OdotBackupService.buildFileName();
    return bridge.exportAndShare(fileName: fileName, jsonContent: jsonContent);
  }

  Future<OdotBackupPreview> restoreBackupFromJson(String rawJson) =>
      _enqueue(() async {
        final preview =
            await _ref.read(backupServiceProvider).restoreFromJson(rawJson);
        final repo = _ref.read(noteRepositoryProvider);
        final targetProfileId = preview.preferences?.activeProfileId ??
            preview.profiles.first.id;
        final activeProfile = preview.profiles.firstWhere(
          (p) => p.id == targetProfileId,
          orElse: () => preview.profiles.first,
        );
        final active = await repo.getActiveNote(activeProfile.id);

        final lockService = _ref.read(lockScreenServiceProvider);
        if (active != null && active.isLive) {
          await lockService.startOrUpdateLive(
            active,
            profileName: activeProfile.name,
            themeId: activeProfile.themePreset.id,
          );
        } else {
          await lockService.endLive();
        }

        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: active,
              profileName: activeProfile.name,
              themePreset: activeProfile.themePreset,
              fontStyle:
                  preview.preferences?.fontStyle ?? _ref.read(fontStyleProvider),
            );
        return preview;
      });

  /// Cleans [rawTranscript] using the local [LogicalNoteProcessor], saves it
  /// (plus any parsed spoken times & alarms) to the active profile card, and
  /// optionally activates `● Live`.
  Future<NoteModel?> commitVoiceTranscript(String rawTranscript) =>
      _enqueue(() async {
        final processor = _ref.read(logicalNoteProcessorProvider);
        final cleaned = processor.clean(rawTranscript);
        if (cleaned.isEmpty) {
          return null;
        }
        return _commitCleanedVoiceLocked(cleaned, appendAsTodos: false);
      });

  /// Drains queued background Siri / Google Assistant utterances captured while
  /// the app was closed, converting each item (and any spoken times) into
  /// structured todos and OS alarms on the active profile.
  Future<NoteModel?> drainPendingBackgroundVoiceQueue() async {
    final queued = await _ref
        .read(voiceBridgeServiceProvider)
        .consumePendingVoiceQueue();
    if (queued.isEmpty) return null;

    return _enqueue(() async {
      final processor = _ref.read(logicalNoteProcessorProvider);
      NoteModel? lastSaved;
      for (final raw in queued) {
        final cleaned = processor.clean(raw);
        if (cleaned.isEmpty) continue;
        lastSaved = await _commitCleanedVoiceLocked(
          cleaned,
          appendAsTodos: true,
        );
      }
      return lastSaved;
    });
  }

  Future<NoteModel?> _commitCleanedVoiceLocked(
    CleanedNoteResult cleaned, {
    required bool appendAsTodos,
  }) async {
    final repo = _ref.read(noteRepositoryProvider);
    final profile = _ref.read(activeProfileProvider);
    final autoGoLive = _ref.read(autoGoLiveOnVoiceProvider);
    final lockService = _ref.read(lockScreenServiceProvider);
    final widgetService = _ref.read(homeWidgetServiceProvider);

    final hasParsedTimes = cleaned.todos.any((t) => t.hasScheduledTime);
    final useStructuredTodos = cleaned.todos.isNotEmpty &&
        (appendAsTodos || profile.showCheckboxes || hasParsedTimes);

    late NoteModel saved;
    List<TodoItemModel> todos = const [];

    if (useStructuredTodos) {
      if (!appendAsTodos) {
        final existingTodos = await repo.getTodoItems(profile.id);
        final oldScheduledIds = existingTodos
            .where((t) => t.hasScheduledTime)
            .map((t) => t.id)
            .toList(growable: false);
        await repo.clearActiveTodos(profile.id);
        if (oldScheduledIds.isNotEmpty) {
          await _ref
              .read(todoSchedulerBridgeProvider)
              .cancelTodoNotifications(oldScheduledIds);
        }
      }

      for (final parsed in cleaned.todos) {
        var created = await repo.addTodoItem(profile.id, parsed.title);
        if (parsed.hasScheduledTime) {
          created = await repo.setTodoScheduledTime(
                created.id,
                hour: parsed.scheduledHour,
                minute: parsed.scheduledMinute,
              ) ??
              created;
          await _syncTodoSchedule(created, profile);
        }
      }

      todos = await repo.getTodoItems(profile.id);
      saved = (await repo.getActiveNote(profile.id)) ??
          await repo.upsertActiveNote(profile.id, cleaned.cleanedText);
    } else {
      saved = await repo.upsertActiveNote(profile.id, cleaned.cleanedText);
      todos = await repo.getTodoItems(profile.id);
    }

    final shouldGoLive = cleaned.triggerGoLive || autoGoLive;
    final formattedForSurface = _formatNoteForExternalSurfaces(
          active: saved,
          todos: todos,
          showCheckboxes: profile.showCheckboxes,
        ) ??
        saved;

    if (shouldGoLive) {
      saved = await repo.setActiveLive(profile.id, true) ?? saved;
      final refreshedSurface = formattedForSurface.copyWith(isLive: true);
      final outcome = await lockService.startOrUpdateLive(
        refreshedSurface,
        profileName: profile.name,
        themeId: profile.themePreset.id,
        requestPermission: true,
      );
      _ref.read(liveSurfaceOutcomeProvider.notifier).state = outcome;
      if (outcome.isPermissionDenied) {
        saved = await repo.setActiveLive(profile.id, false) ?? saved;
      }
    } else if (saved.isLive) {
      await lockService.startOrUpdateLive(
        formattedForSurface,
        profileName: profile.name,
        themeId: profile.themePreset.id,
      );
    }

    final finalSurface = _formatNoteForExternalSurfaces(
          active: saved,
          todos: todos,
          showCheckboxes: profile.showCheckboxes,
        ) ??
        saved;
    await widgetService.syncActiveNote(
      note: finalSurface,
      profileName: profile.name,
      themePreset: profile.themePreset,
      fontStyle: _ref.read(fontStyleProvider),
    );
    return saved;
  }
}
