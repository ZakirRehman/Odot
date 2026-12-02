import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/haptics/odot_haptics.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/backup/odot_backup_service.dart';
import 'package:odot/domain/models/profile_model.dart';
import 'package:odot/domain/voice/local_stt_service.dart';
import 'package:odot/domain/voice/logic_cleaner.dart';
import 'package:odot/platform_bridges/backup_bridge_service.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/platform_bridges/todo_scheduler_bridge.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';

/// Overridden in `main.dart` after async platform detection; defaults to modern
/// profile in isolated tests unless overridden.
final deviceCapabilitiesProvider = Provider<DeviceCapabilities>((ref) {
  return const DeviceCapabilities.modern();
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final noteRepositoryProvider = Provider<NoteRepository>((ref) {
  return NoteRepository(ref.watch(appDatabaseProvider));
});

final lockScreenServiceProvider = Provider<LockScreenService>((ref) {
  final service = LiveSurfaceLockScreenService(
    capabilities: ref.watch(deviceCapabilitiesProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

final homeWidgetServiceProvider = Provider<HomeWidgetService>((ref) {
  return MethodChannelHomeWidgetService();
});

final todoSchedulerBridgeProvider = Provider<TodoSchedulerBridge>((ref) {
  final bridge = MethodChannelTodoSchedulerBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

final profilesStreamProvider = StreamProvider<List<ProfileModel>>((ref) {
  return ref.watch(noteRepositoryProvider).watchProfiles();
});

final preferencesStreamProvider = StreamProvider<AppPreferencesModel>((ref) {
  return ref.watch(noteRepositoryProvider).watchPreferences();
});

final activeProfileProvider = Provider<ProfileModel>((ref) {
  final profiles = ref.watch(profilesStreamProvider).valueOrNull ?? const [];
  final prefs = ref.watch(preferencesStreamProvider).valueOrNull;
  if (profiles.isEmpty) {
    return ProfileModel(
      id: prefs?.activeProfileId ?? 1,
      name: 'Personal',
      themePreset: OdotThemePreset.studioObsidian,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
  final targetId = prefs?.activeProfileId;
  return profiles.firstWhere(
    (p) => p.id == targetId,
    orElse: () => profiles.first,
  );
});

final activeThemePresetProvider = Provider<OdotThemePreset>((ref) {
  return ref.watch(activeProfileProvider).themePreset;
});

final odotThemeExtensionProvider = Provider<OdotThemeExtension>((ref) {
  final preset = ref.watch(activeThemePresetProvider);
  return OdotThemeExtension.fromPreset(preset);
});

final fontStyleProvider = Provider<OdotFontStyle>((ref) {
  return ref.watch(preferencesStreamProvider).valueOrNull?.fontStyle ??
      OdotFontStyle.sans;
});

final wallpaperPathProvider = Provider<String?>((ref) {
  return ref.watch(preferencesStreamProvider).valueOrNull?.wallpaperPath;
});

final quickStartKeyboardProvider = Provider<bool>((ref) {
  return ref.watch(preferencesStreamProvider).valueOrNull?.quickStartKeyboard ??
      true;
});

final autoGoLiveOnVoiceProvider = Provider<bool>((ref) {
  return ref.watch(preferencesStreamProvider).valueOrNull?.autoGoLiveOnVoice ??
      false;
});

final hasCompletedOnboardingProvider = Provider<bool>((ref) {
  return ref
          .watch(preferencesStreamProvider)
          .valueOrNull
          ?.hasCompletedOnboarding ??
      true;
});

final hasCompletedOnboardingAsyncProvider = Provider<bool?>((ref) {
  return ref
      .watch(preferencesStreamProvider)
      .valueOrNull
      ?.hasCompletedOnboarding;
});

final hasSeenSplashOverrideProvider = Provider<bool?>((ref) => null);

final deepLinkBypassSplashProvider = Provider<bool>((ref) => false);

final hasSeenSplashAsyncProvider = Provider<bool?>((ref) {
  return ref.watch(hasSeenSplashOverrideProvider) ??
      ref.watch(preferencesStreamProvider).valueOrNull?.hasSeenSplash;
});

final hapticsEnabledProvider = Provider<bool>((ref) {
  return ref.watch(preferencesStreamProvider).valueOrNull?.hapticsEnabled ??
      true;
});

final odotHapticsProvider = Provider<OdotHaptics>((ref) {
  return OdotHaptics(enabled: ref.watch(hapticsEnabledProvider));
});

final backupServiceProvider = Provider<OdotBackupService>((ref) {
  return OdotBackupService(ref.watch(noteRepositoryProvider));
});

final backupBridgeServiceProvider = Provider<BackupBridgeService>((ref) {
  return MethodChannelBackupBridgeService();
});

final logicalNoteProcessorProvider = Provider<LogicalNoteProcessor>((ref) {
  final caps = ref.watch(deviceCapabilitiesProvider);
  return LogicalNoteProcessor.resolve(caps);
});

final localSttServiceProvider = Provider<LocalSttService>((ref) {
  final service = SpeechToTextLocalSttService(
    capabilities: ref.watch(deviceCapabilitiesProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

final voiceBridgeServiceProvider = Provider<VoiceBridgeService>((ref) {
  final bridge = MethodChannelVoiceBridgeService();
  ref.onDispose(bridge.dispose);
  return bridge;
});
