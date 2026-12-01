import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';

/// Platform abstraction for Home Screen widget synchronization (`WidgetKit` /
/// Android `AppWidgetProvider`).
abstract interface class HomeWidgetService {
  Future<void> syncActiveNote({
    required NoteModel? note,
    String profileName = 'Personal',
    required OdotThemePreset themePreset,
    required OdotFontStyle fontStyle,
  });
}

/// Production `home_widget` bridge syncing ODOT's active note & theme payload
/// to iOS `WidgetKit` (`group.com.alldotstudios.odot`) and Android
/// `OdotNoteWidgetProvider`.
class MethodChannelHomeWidgetService implements HomeWidgetService {
  static const String appGroupId = 'group.com.alldotstudios.odot';
  static const String iosWidgetName = 'OdotNoteWidget';
  static const String androidProviderQualifiedName =
      'com.alldotstudios.odot.widget.OdotNoteWidgetProvider';

  bool _groupConfigured = false;

  @override
  Future<void> syncActiveNote({
    required NoteModel? note,
    String profileName = 'Personal',
    required OdotThemePreset themePreset,
    required OdotFontStyle fontStyle,
  }) async {
    if (kIsWeb) return;

    try {
      if (!_groupConfigured) {
        await HomeWidget.setAppGroupId(appGroupId);
        _groupConfigured = true;
      }

      final updatedAtIso =
          (note?.updatedAt ?? DateTime.now()).toUtc().toIso8601String();
      await HomeWidget.saveWidgetData<String>('noteText', note?.content ?? '');
      await HomeWidget.saveWidgetData<String>('profileName', profileName);
      await HomeWidget.saveWidgetData<bool>('isLive', note?.isLive ?? false);
      await HomeWidget.saveWidgetData<String>('themeId', themePreset.id);
      await HomeWidget.saveWidgetData<String>('fontStyle', fontStyle.id);
      await HomeWidget.saveWidgetData<String>('updatedAt', updatedAtIso);

      await HomeWidget.updateWidget(
        name: iosWidgetName,
        iOSName: iosWidgetName,
        androidName: 'OdotNoteWidgetProvider',
        qualifiedAndroidName: androidProviderQualifiedName,
      );
    } on MissingPluginException {
      // Safe no-op on desktop/unsupported targets.
    } on PlatformException {
      // Never crash note mutations if widget timeline reload fails.
    }
  }
}

/// Deterministic in-memory implementation for unit/widget tests.
class StubHomeWidgetService implements HomeWidgetService {
  NoteModel? lastSyncedNote;
  String? lastSyncedProfileName;
  OdotThemePreset? lastSyncedTheme;
  OdotFontStyle? lastSyncedFont;

  @override
  Future<void> syncActiveNote({
    required NoteModel? note,
    String profileName = 'Personal',
    required OdotThemePreset themePreset,
    required OdotFontStyle fontStyle,
  }) async {
    lastSyncedNote = note;
    lastSyncedProfileName = profileName;
    lastSyncedTheme = themePreset;
    lastSyncedFont = fontStyle;
  }
}
