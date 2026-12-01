import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/backup/odot_backup_service.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/voice/logic_cleaner.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

/// Most recent Lock Screen / Live Surface bridge outcome (used to surface
/// permission-denied prompts with an Open Settings shortcut).
final liveSurfaceOutcomeProvider =
    StateProvider<LiveSurfaceOutcome?>((ref) => null);

/// Watches the single active note for the currently selected profile.
final activeNoteStreamProvider = StreamProvider<NoteModel?>((ref) {
  final profile = ref.watch(activeProfileProvider);
  return ref.watch(noteRepositoryProvider).watchActiveNote(profile.id);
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

        final lockService = _ref.read(lockScreenServiceProvider);
        if (updated.isLive) {
          final outcome = await lockService.startOrUpdateLive(
            updated,
            profileName: profile.name,
            themeId: profile.themePreset.id,
            requestPermission: true,
          );
          _ref.read(liveSurfaceOutcomeProvider.notifier).state = outcome;
          if (outcome.isPermissionDenied) {
            updated = await repo.setActiveLive(profile.id, false) ?? updated;
          }
        } else {
          _ref.read(liveSurfaceOutcomeProvider.notifier).state = null;
          await lockService.endLive();
        }

        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: updated,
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
        await repo.archiveActiveNote(profile.id);
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
      });

  Future<void> trashActiveNote() => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        await repo.trashActiveNote(profile.id);
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
              profileName: profile.name,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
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
        final active = await repo.getActiveNote(profileId);
        final profiles = _ref.read(profilesStreamProvider).valueOrNull ?? const [];
        final nextProfile = profiles.where((p) => p.id == profileId).firstOrNull;
        final nextName = nextProfile?.name ?? 'Personal';
        final nextPreset =
            nextProfile?.themePreset ?? OdotThemePreset.studioObsidian;

        final lockService = _ref.read(lockScreenServiceProvider);
        if (active != null && active.isLive) {
          await lockService.startOrUpdateLive(
            active,
            profileName: nextName,
            themeId: nextPreset.id,
          );
        } else {
          await lockService.endLive();
        }
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: active,
              profileName: nextName,
              themePreset: nextPreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
      });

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
  /// to the active profile card, and optionally activates `● Live`.
  Future<NoteModel?> commitVoiceTranscript(String rawTranscript) =>
      _enqueue(() async {
        final processor = _ref.read(logicalNoteProcessorProvider);
        final cleaned = processor.clean(rawTranscript);
        if (cleaned.isEmpty) {
          return null;
        }

        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        final autoGoLive = _ref.read(autoGoLiveOnVoiceProvider);
        final lockService = _ref.read(lockScreenServiceProvider);
        final widgetService = _ref.read(homeWidgetServiceProvider);

        var saved = await repo.upsertActiveNote(profile.id, cleaned.cleanedText);
        final shouldGoLive = cleaned.triggerGoLive || autoGoLive;
        if (shouldGoLive) {
          saved = await repo.setActiveLive(profile.id, true) ?? saved;
          final outcome = await lockService.startOrUpdateLive(
            saved,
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
            saved,
            profileName: profile.name,
            themeId: profile.themePreset.id,
          );
        }

        await widgetService.syncActiveNote(
          note: saved,
          profileName: profile.name,
          themePreset: profile.themePreset,
          fontStyle: _ref.read(fontStyleProvider),
        );
        return saved;
      });
}
