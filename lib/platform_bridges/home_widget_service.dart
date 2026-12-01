import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';

/// Platform abstraction for Home Screen widget synchronization (`WidgetKit` /
/// Android `AppWidgetProvider`).
///
/// Phase 4 will wire `home_widget` App Group / SharedPreferences storage and
/// native widget timeline reloads behind this interface.
abstract interface class HomeWidgetService {
  Future<void> syncActiveNote({
    required NoteModel? note,
    required OdotThemePreset themePreset,
    required OdotFontStyle fontStyle,
  });
}

/// Phase 1–2 safe no-op implementation used until Phase 4 native widgets are
/// configured.
class StubHomeWidgetService implements HomeWidgetService {
  NoteModel? lastSyncedNote;
  OdotThemePreset? lastSyncedTheme;
  OdotFontStyle? lastSyncedFont;

  @override
  Future<void> syncActiveNote({
    required NoteModel? note,
    required OdotThemePreset themePreset,
    required OdotFontStyle fontStyle,
  }) async {
    lastSyncedNote = note;
    lastSyncedTheme = themePreset;
    lastSyncedFont = fontStyle;
  }
}
