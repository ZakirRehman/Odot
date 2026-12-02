import 'package:flutter/foundation.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';

/// Domain entity representing an independent workspace profile (e.g. Personal, Work).
@immutable
class ProfileModel {
  const ProfileModel({
    required this.id,
    required this.name,
    required this.themePreset,
    required this.createdAt,
    this.showCheckboxes = false,
  });

  final int id;
  final String name;
  final OdotThemePreset themePreset;
  final DateTime createdAt;
  final bool showCheckboxes;

  ProfileModel copyWith({
    int? id,
    String? name,
    OdotThemePreset? themePreset,
    DateTime? createdAt,
    bool? showCheckboxes,
  }) {
    return ProfileModel(
      id: id ?? this.id,
      name: name ?? this.name,
      themePreset: themePreset ?? this.themePreset,
      createdAt: createdAt ?? this.createdAt,
      showCheckboxes: showCheckboxes ?? this.showCheckboxes,
    );
  }
}

/// Persisted global user preferences stored locally in Drift.
@immutable
class AppPreferencesModel {
  const AppPreferencesModel({
    required this.activeProfileId,
    required this.fontStyle,
    this.wallpaperPath,
    this.quickStartKeyboard = true,
    this.autoGoLiveOnVoice = false,
    this.hasCompletedOnboarding = false,
    this.hasSeenSplash = false,
    this.hapticsEnabled = true,
  });

  final int activeProfileId;
  final OdotFontStyle fontStyle;
  final String? wallpaperPath;
  final bool quickStartKeyboard;
  final bool autoGoLiveOnVoice;
  final bool hasCompletedOnboarding;
  final bool hasSeenSplash;
  final bool hapticsEnabled;

  AppPreferencesModel copyWith({
    int? activeProfileId,
    OdotFontStyle? fontStyle,
    String? wallpaperPath,
    bool clearWallpaperPath = false,
    bool? quickStartKeyboard,
    bool? autoGoLiveOnVoice,
    bool? hasCompletedOnboarding,
    bool? hasSeenSplash,
    bool? hapticsEnabled,
  }) {
    return AppPreferencesModel(
      activeProfileId: activeProfileId ?? this.activeProfileId,
      fontStyle: fontStyle ?? this.fontStyle,
      wallpaperPath:
          clearWallpaperPath ? null : (wallpaperPath ?? this.wallpaperPath),
      quickStartKeyboard: quickStartKeyboard ?? this.quickStartKeyboard,
      autoGoLiveOnVoice: autoGoLiveOnVoice ?? this.autoGoLiveOnVoice,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      hasSeenSplash: hasSeenSplash ?? this.hasSeenSplash,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }
}
