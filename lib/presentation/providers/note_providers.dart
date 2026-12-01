import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/voice/logic_cleaner.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

/// Watches the single active note for the currently selected profile.
final activeNoteStreamProvider = StreamProvider<NoteModel?>((ref) {
  final profile = ref.watch(activeProfileProvider);
  return ref.watch(noteRepositoryProvider).watchActiveNote(profile.id);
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
        themePreset: theme,
        fontStyle: font,
      );
      return null;
    }

    final saved = await repo.upsertActiveNote(profile.id, rawContent);
    if (saved.isLive) {
      await lockService.startOrUpdateLive(saved);
    }
    await widgetService.syncActiveNote(
      note: saved,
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
        final updated = await repo.setActiveLive(profile.id, nextLive);
        if (updated == null) return null;

        final lockService = _ref.read(lockScreenServiceProvider);
        if (updated.isLive) {
          await lockService.startOrUpdateLive(updated);
        } else {
          await lockService.endLive();
        }

        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: updated,
              themePreset: profile.themePreset,
              fontStyle: _ref.read(fontStyleProvider),
            );
        return updated;
      });

  Future<void> archiveActiveNote() => _enqueue(() async {
        final repo = _ref.read(noteRepositoryProvider);
        final profile = _ref.read(activeProfileProvider);
        await repo.archiveActiveNote(profile.id);
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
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
        final lockService = _ref.read(lockScreenServiceProvider);
        if (active != null && active.isLive) {
          await lockService.startOrUpdateLive(active);
        } else {
          await lockService.endLive();
        }
        final profiles = _ref.read(profilesStreamProvider).valueOrNull ?? const [];
        final nextProfile = profiles.where((p) => p.id == profileId).firstOrNull;
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: active,
              themePreset:
                  nextProfile?.themePreset ?? OdotThemePreset.studioObsidian,
              fontStyle: _ref.read(fontStyleProvider),
            );
      });

  Future<void> createProfile(String name) => _enqueue(() async {
        final currentPreset = _ref.read(activeThemePresetProvider);
        await _ref.read(noteRepositoryProvider).createProfile(
              name,
              themePreset: currentPreset,
            );
        await _ref.read(lockScreenServiceProvider).endLive();
        await _ref.read(homeWidgetServiceProvider).syncActiveNote(
              note: null,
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
    await _ref.read(homeWidgetServiceProvider).syncActiveNote(
          note: active,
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
          await lockService.startOrUpdateLive(saved);
        } else if (saved.isLive) {
          await lockService.startOrUpdateLive(saved);
        }

        await widgetService.syncActiveNote(
          note: saved,
          themePreset: profile.themePreset,
          fontStyle: _ref.read(fontStyleProvider),
        );
        return saved;
      });
}
