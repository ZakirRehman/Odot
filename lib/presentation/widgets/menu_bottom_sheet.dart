import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/backup/odot_backup_service.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/models/profile_model.dart';
import 'package:odot/presentation/providers/note_providers.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/widgets/archive_view.dart';

/// Translucent `•••` settings, profiles, themes, typography, and archive sheet.
class OdotMenuSheet extends ConsumerStatefulWidget {
  const OdotMenuSheet({
    super.key,
    required this.onNoteRestored,
    required this.onProfileSwitched,
  });

  final ValueChanged<NoteModel> onNoteRestored;
  final VoidCallback onProfileSwitched;

  static Future<void> show(
    BuildContext context, {
    required ValueChanged<NoteModel> onNoteRestored,
    required VoidCallback onProfileSwitched,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (_) => OdotMenuSheet(
        onNoteRestored: onNoteRestored,
        onProfileSwitched: onProfileSwitched,
      ),
    );
  }

  @override
  ConsumerState<OdotMenuSheet> createState() => _OdotMenuSheetState();
}

class _OdotMenuSheetState extends ConsumerState<OdotMenuSheet> {
  bool _isAddingProfile = false;
  bool _isMutatingProfile = false;
  bool _isBackupBusy = false;
  String? _statusMessage;
  late final Future<bool> _canPinTileFuture;
  final TextEditingController _profileNameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _canPinTileFuture =
        ref.read(voiceBridgeServiceProvider).canPinQuickSettingsTile();
  }

  @override
  void dispose() {
    _profileNameController.dispose();
    super.dispose();
  }

  Future<void> _submitNewProfile() async {
    if (_isMutatingProfile) return;
    final name = _profileNameController.text.trim();
    if (name.isEmpty) {
      setState(() => _isAddingProfile = false);
      return;
    }
    _isMutatingProfile = true;
    try {
      await ref.read(noteActionsProvider).createProfile(name);
      if (!mounted) return;
      _profileNameController.clear();
      setState(() => _isAddingProfile = false);
      widget.onProfileSwitched();
    } finally {
      _isMutatingProfile = false;
    }
  }

  Future<void> _selectWallpaper() async {
    final actions = ref.read(noteActionsProvider);
    final currentWallpaper = ref.read(wallpaperPathProvider);

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked != null) {
        await actions.setWallpaperPath(picked.path);
        return;
      }
      // If user cancels picker, still allow switching if one was previously saved
      if (currentWallpaper != null) {
        await actions.setThemePreset(OdotThemePreset.wallpaperGlass);
      }
    } on PlatformException {
      // Gracefully activate Wallpaper Glass fallback when gallery is unavailable
      await actions.setThemePreset(OdotThemePreset.wallpaperGlass);
    } catch (_) {
      await actions.setThemePreset(OdotThemePreset.wallpaperGlass);
    }
  }

  Future<void> _handlePinQuickSettingsTile() async {
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    final pinned = await ref
        .read(voiceBridgeServiceProvider)
        .requestAddQuickSettingsTile();
    if (!mounted) return;
    setState(() {
      _statusMessage = pinned
          ? 'Odot Voice Quick Settings prompt opened.'
          : 'Open Quick Settings edit panel to add Odot Voice.';
    });
  }

  Future<void> _handleExportBackup() async {
    if (_isBackupBusy) return;
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    setState(() {
      _isBackupBusy = true;
      _statusMessage = null;
    });
    try {
      final fileName =
          await ref.read(noteActionsProvider).exportBackupAndShare();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Backup ready: $fileName';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message ?? 'Could not export backup.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not export backup.';
      });
    } finally {
      if (mounted) {
        setState(() => _isBackupBusy = false);
      }
    }
  }

  Future<void> _handleRestoreBackup() async {
    if (_isBackupBusy) return;
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    setState(() {
      _isBackupBusy = true;
      _statusMessage = null;
    });

    try {
      final rawJson =
          await ref.read(backupBridgeServiceProvider).pickBackupJson();
      if (!mounted || rawJson == null || rawJson.trim().isEmpty) return;

      final preview =
          ref.read(backupServiceProvider).parseAndValidate(rawJson);
      final confirmed = await _showRestorePreviewDialog(preview);
      if (!mounted || confirmed != true) return;

      await ref.read(noteActionsProvider).restoreBackupFromJson(rawJson);
      if (!mounted) return;
      widget.onProfileSwitched();
      setState(() {
        _statusMessage =
            'Restored ${preview.profiles.length} profile(s) & ${preview.notes.length} note(s).';
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message ?? 'Could not open backup file.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not restore backup file.';
      });
    } finally {
      if (mounted) {
        setState(() => _isBackupBusy = false);
      }
    }
  }

  Future<bool?> _showRestorePreviewDialog(OdotBackupPreview preview) {
    final theme = ref.read(odotThemeExtensionProvider);
    final caps = ref.read(deviceCapabilitiesProvider);

    return showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: OdotGlassSurface(
          key: const ValueKey('restore_preview_dialog'),
          borderRadius: BorderRadius.circular(24),
          blurSigma: 24,
          borderWidth: 1.1,
          capabilities: caps,
          baseTint: theme.sheetBackgroundTint,
          gradientColors: [
            theme.cardGradientTopLeft,
            theme.cardGradientBottomRight,
          ],
          legacyFallbackColors: [
            theme.sheetBackgroundTint,
            theme.sheetBackgroundTint,
          ],
          borderColors: [
            OdotGlassPalette.orchidMagenta.withValues(alpha: 0.45),
            theme.cardBorderBottomRight,
          ],
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Restore ODOT Backup?',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: theme.primaryInk,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'This replaces your current profiles and notes with ${preview.profiles.length} profile(s) and ${preview.notes.length} note(s).',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: theme.secondaryInk,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: Text(
                      'Cancel',
                      style: TextStyle(color: theme.secondaryInk),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('confirm_restore_backup_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: OdotGlassPalette.electricViolet,
                      foregroundColor: OdotGlassPalette.pureFrostWhite,
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Restore'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(odotThemeExtensionProvider);
    final caps = ref.watch(deviceCapabilitiesProvider);
    final profiles = ref.watch(profilesStreamProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final activeFont = ref.watch(fontStyleProvider);
    final autoGoLiveOnVoice = ref.watch(autoGoLiveOnVoiceProvider);
    final hapticsEnabled = ref.watch(hapticsEnabledProvider);
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.84;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: OdotGlassSurface(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          blurSigma: 24,
          borderWidth: 1.2,
          capabilities: caps,
          baseTint: theme.sheetBackgroundTint,
          gradientColors: [
            theme.cardGradientTopLeft,
            theme.cardGradientBottomRight,
          ],
          legacyFallbackColors: [
            theme.sheetBackgroundTint,
            theme.sheetBackgroundTint,
          ],
          borderColors: [
            theme.cardBorderTopLeft,
            theme.sheetBorderColor,
          ],
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: theme.secondaryInk.withValues(alpha: 0.40),
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // 1. Active Profile Selector
                _SectionLabel(label: 'PROFILE', theme: theme),
                const SizedBox(height: 10),
                _ProfileSelectorRow(
                  profiles: profiles,
                  activeProfile: activeProfile,
                  theme: theme,
                  capabilities: caps,
                  isAddingProfile: _isAddingProfile,
                  profileNameController: _profileNameController,
                  onSelectProfile: (id) async {
                    if (_isMutatingProfile) return;
                    _isMutatingProfile = true;
                    try {
                      await ref.read(noteActionsProvider).switchProfile(id);
                      if (!mounted) return;
                      widget.onProfileSwitched();
                    } finally {
                      _isMutatingProfile = false;
                    }
                  },
                  onStartAddProfile: () {
                    setState(() => _isAddingProfile = true);
                  },
                  onSubmitNewProfile: _submitNewProfile,
                  onCancelAddProfile: () {
                    _profileNameController.clear();
                    setState(() => _isAddingProfile = false);
                  },
                ),
                const SizedBox(height: 20),

                // 2. Glass Theme Switcher
                _SectionLabel(label: 'GLASS THEME', theme: theme),
                const SizedBox(height: 10),
                _ThemeSwitcherRow(
                  activePreset: activeProfile.themePreset,
                  theme: theme,
                  capabilities: caps,
                  onSelectPreset: (preset) async {
                    if (preset == OdotThemePreset.wallpaperGlass) {
                      await _selectWallpaper();
                    } else {
                      await ref
                          .read(noteActionsProvider)
                          .setThemePreset(preset);
                    }
                  },
                ),
                const SizedBox(height: 20),

                // 3. Typography Toggle
                _SectionLabel(label: 'TYPOGRAPHY', theme: theme),
                const SizedBox(height: 10),
                _TypographySegmentedBar(
                  activeFont: activeFont,
                  theme: theme,
                  capabilities: caps,
                  onSelectFont: (font) {
                    ref.read(noteActionsProvider).setFontStyle(font);
                  },
                ),
                const SizedBox(height: 20),

                // 3.5 Voice & Quick Launch Preferences
                _SectionLabel(label: 'VOICE & QUICK LAUNCH', theme: theme),
                const SizedBox(height: 10),
                _GlassToggleRow(
                  key: const ValueKey('auto_go_live_voice_toggle'),
                  title: 'Auto Go Live on Voice Note',
                  subtitle: 'Pin spoken notes directly to Lock Screen',
                  value: autoGoLiveOnVoice,
                  theme: theme,
                  capabilities: caps,
                  onChanged: (enabled) {
                    unawaited(ref.read(odotHapticsProvider).onCardTap());
                    ref.read(noteActionsProvider).setAutoGoLiveOnVoice(enabled);
                  },
                ),
                const SizedBox(height: 10),
                _GlassToggleRow(
                  key: const ValueKey('haptics_enabled_toggle'),
                  title: 'Tactile Haptics',
                  subtitle: 'Subtle physical pulse on Done & Go Live',
                  value: hapticsEnabled,
                  theme: theme,
                  capabilities: caps,
                  onChanged: (enabled) {
                    ref.read(noteActionsProvider).setHapticsEnabled(enabled);
                  },
                ),
                FutureBuilder<bool>(
                  future: _canPinTileFuture,
                  builder: (context, snapshot) {
                    if (snapshot.data != true) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _GlassActionRow(
                        key: const ValueKey('pin_qs_tile_button'),
                        title: 'Pin Quick Settings Tile',
                        subtitle: 'Add Odot Voice directly to Quick Settings',
                        icon: Icons.graphic_eq_rounded,
                        theme: theme,
                        capabilities: caps,
                        onTap: _handlePinQuickSettingsTile,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                _GlassActionRow(
                  key: const ValueKey('replay_onboarding_button'),
                  title: 'Replay Welcome Tour',
                  subtitle: 'Review the 3-step ODOT glass walkthrough',
                  icon: Icons.auto_awesome_rounded,
                  theme: theme,
                  capabilities: caps,
                  onTap: () async {
                    unawaited(ref.read(odotHapticsProvider).onCardTap());
                    await ref
                        .read(noteActionsProvider)
                        .setHasCompletedOnboarding(false);
                    if (!context.mounted) return;
                    Navigator.of(context).pop();
                  },
                ),
                const SizedBox(height: 22),

                // 4. Local Backup & Restore
                _SectionLabel(label: 'BACKUP & RESTORE', theme: theme),
                const SizedBox(height: 10),
                if (_statusMessage != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _statusMessage!,
                      key: const ValueKey('menu_status_message'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: OdotGlassPalette.orchidMagenta,
                      ),
                    ),
                  ),
                ],
                _GlassActionRow(
                  key: const ValueKey('export_backup_button'),
                  title: 'Export .odot Backup',
                  subtitle: _isBackupBusy
                      ? 'Preparing backup archive...'
                      : 'Save profiles, notes & themes offline',
                  icon: Icons.ios_share_rounded,
                  theme: theme,
                  capabilities: caps,
                  onTap: _isBackupBusy ? null : _handleExportBackup,
                ),
                const SizedBox(height: 10),
                _GlassActionRow(
                  key: const ValueKey('restore_backup_button'),
                  title: 'Restore .odot Backup',
                  subtitle: 'Import notes from a saved .odot file',
                  icon: Icons.restore_page_rounded,
                  theme: theme,
                  capabilities: caps,
                  onTap: _isBackupBusy ? null : _handleRestoreBackup,
                ),
                const SizedBox(height: 22),

                // 5. Archive History
                _SectionLabel(label: 'ARCHIVE', theme: theme),
                const SizedBox(height: 10),
                ArchiveView(
                  onNoteRestored: (restored) {
                    if (!mounted) return;
                    Navigator.of(context).pop();
                    widget.onNoteRestored(restored);
                  },
                ),
                const SizedBox(height: 20),

                // 5. Studio Footer
                Center(
                  child: Text(
                    'odot • Crafted by AllDotStudios',
                    style: TextStyle(
                      fontSize: 12,
                      letterSpacing: 0.2,
                      color: theme.secondaryInk.withValues(alpha: 0.62),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.label,
    required this.theme,
  });

  final String label;
  final OdotThemeExtension theme;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.1,
        color: theme.secondaryInk,
      ),
    );
  }
}

class _ProfileSelectorRow extends StatelessWidget {
  const _ProfileSelectorRow({
    required this.profiles,
    required this.activeProfile,
    required this.theme,
    required this.capabilities,
    required this.isAddingProfile,
    required this.profileNameController,
    required this.onSelectProfile,
    required this.onStartAddProfile,
    required this.onSubmitNewProfile,
    required this.onCancelAddProfile,
  });

  final List<ProfileModel> profiles;
  final ProfileModel activeProfile;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final bool isAddingProfile;
  final TextEditingController profileNameController;
  final ValueChanged<int> onSelectProfile;
  final VoidCallback onStartAddProfile;
  final VoidCallback onSubmitNewProfile;
  final VoidCallback onCancelAddProfile;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final profile in profiles)
          _GlassChip(
            label: profile.name,
            selected: profile.id == activeProfile.id,
            theme: theme,
            capabilities: capabilities,
            onTap: () => onSelectProfile(profile.id),
          ),
        if (!isAddingProfile)
          _GlassChip(
            label: '+ New',
            selected: false,
            theme: theme,
            capabilities: capabilities,
            onTap: onStartAddProfile,
          )
        else
          SizedBox(
            width: 170,
            child: OdotGlassSurface(
              borderRadius: BorderRadius.circular(999),
              enableBlur: false,
              capabilities: capabilities,
              gradientColors: [
                theme.buttonFrostTopLeft,
                theme.buttonFrostBottomRight,
              ],
              borderColors: [
                OdotGlassPalette.electricViolet.withValues(alpha: 0.60),
                OdotGlassPalette.orchidMagenta.withValues(alpha: 0.50),
              ],
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('new_profile_name_field'),
                      controller: profileNameController,
                      autofocus: true,
                      maxLength: 24,
                      onSubmitted: (_) => onSubmitNewProfile(),
                      style: TextStyle(fontSize: 13.5, color: theme.primaryInk),
                      decoration: InputDecoration(
                        hintText: 'Profile name',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: theme.placeholderInk,
                        ),
                        counterText: '',
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                  GestureDetector(
                    key: const ValueKey('submit_new_profile_button'),
                    onTap: onSubmitNewProfile,
                    child: Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: theme.primaryInk,
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: onCancelAddProfile,
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: theme.secondaryInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({
    required this.label,
    required this.selected,
    required this.theme,
    required this.capabilities,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: OdotGlassSurface(
        borderRadius: BorderRadius.circular(999),
        enableBlur: false,
        capabilities: capabilities,
        baseTint: selected ? theme.donePillBaseTint : null,
        gradientColors: selected
            ? [theme.donePillTopLeft, theme.donePillBottomRight]
            : [theme.buttonFrostTopLeft, theme.buttonFrostBottomRight],
        borderColors: selected
            ? [
                theme.donePillBorderTopLeft,
                theme.donePillBorderBottomRight,
              ]
            : [theme.buttonBorderTopLeft, theme.buttonBorderBottomRight],
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? theme.buttonInk : theme.primaryInk,
          ),
        ),
      ),
    );
  }
}

class _ThemeSwitcherRow extends StatelessWidget {
  const _ThemeSwitcherRow({
    required this.activePreset,
    required this.theme,
    required this.capabilities,
    required this.onSelectPreset,
  });

  final OdotThemePreset activePreset;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final ValueChanged<OdotThemePreset> onSelectPreset;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final preset in OdotThemePreset.values) ...[
          Expanded(
            child: _ThemeSwatchButton(
              preset: preset,
              selected: preset == activePreset,
              theme: theme,
              capabilities: capabilities,
              onTap: () => onSelectPreset(preset),
            ),
          ),
          if (preset != OdotThemePreset.values.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _ThemeSwatchButton extends StatelessWidget {
  const _ThemeSwatchButton({
    required this.preset,
    required this.selected,
    required this.theme,
    required this.capabilities,
    required this.onTap,
  });

  final OdotThemePreset preset;
  final bool selected;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = OdotThemeExtension.fromPreset(preset);

    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          OdotGlassSurface(
            height: 46,
            borderRadius: BorderRadius.circular(14),
            enableBlur: false,
            capabilities: capabilities,
            gradientColors: [
              preview.canvasTop,
              Color.alphaBlend(preview.orbBottomRight, preview.canvasBottom),
            ],
            borderColors: selected
                ? [
                    OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.90),
                    OdotGlassPalette.orchidMagenta.withValues(alpha: 0.90),
                  ]
                : [theme.buttonBorderTopLeft, theme.buttonBorderBottomRight],
            borderWidth: selected ? 1.8 : 1.0,
            child: Center(
              child: preset == OdotThemePreset.wallpaperGlass
                  ? Icon(
                      Icons.photo_library_outlined,
                      size: 18,
                      color: preview.primaryInk,
                    )
                  : Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            preview.orbTopLeft.withValues(alpha: 0.85),
                            preview.orbBottomRight.withValues(alpha: 0.85),
                          ],
                        ),
                        border: Border.all(
                          color: preview.cardBorderTopLeft,
                          width: 1,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            preset.label.split(' ').last,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? theme.primaryInk : theme.secondaryInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _TypographySegmentedBar extends StatelessWidget {
  const _TypographySegmentedBar({
    required this.activeFont,
    required this.theme,
    required this.capabilities,
    required this.onSelectFont,
  });

  final OdotFontStyle activeFont;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final ValueChanged<OdotFontStyle> onSelectFont;

  @override
  Widget build(BuildContext context) {
    return OdotGlassSurface(
      borderRadius: BorderRadius.circular(14),
      enableBlur: false,
      capabilities: capabilities,
      gradientColors: [
        theme.buttonFrostTopLeft,
        theme.buttonFrostBottomRight,
      ],
      borderColors: [
        theme.buttonBorderTopLeft,
        theme.buttonBorderBottomRight,
      ],
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final font in OdotFontStyle.values)
            Expanded(
              child: GestureDetector(
                onTap: () => onSelectFont(font),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: font == activeFont
                        ? LinearGradient(
                            colors: [
                              theme.donePillTopLeft,
                              theme.donePillBottomRight,
                            ],
                          )
                        : null,
                    color: font == activeFont ? theme.donePillBaseTint : null,
                  ),
                  child: Center(
                    child: Text(
                      font.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: font == activeFont
                            ? FontWeight.w600
                            : FontWeight.w500,
                        fontFamily: font.fontFamily,
                        fontFamilyFallback: font.fontFamilyFallback,
                        color: font == activeFont
                            ? theme.buttonInk
                            : theme.primaryInk,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GlassToggleRow extends StatelessWidget {
  const _GlassToggleRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.theme,
    required this.capabilities,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: OdotGlassSurface(
        borderRadius: BorderRadius.circular(16),
        enableBlur: false,
        capabilities: capabilities,
        gradientColors: [
          theme.buttonFrostTopLeft,
          theme.buttonFrostBottomRight,
        ],
        borderColors: [
          theme.buttonBorderTopLeft,
          value
              ? OdotGlassPalette.orchidMagenta.withValues(alpha: 0.45)
              : theme.buttonBorderBottomRight,
        ],
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: theme.primaryInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.secondaryInk,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeThumbColor: OdotGlassPalette.pureFrostWhite,
              activeTrackColor:
                  OdotGlassPalette.electricViolet.withValues(alpha: 0.72),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassActionRow extends StatelessWidget {
  const _GlassActionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.theme,
    required this.capabilities,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: OdotGlassSurface(
        borderRadius: BorderRadius.circular(16),
        enableBlur: false,
        capabilities: capabilities,
        gradientColors: [
          theme.buttonFrostTopLeft,
          theme.buttonFrostBottomRight,
        ],
        borderColors: [
          theme.buttonBorderTopLeft,
          theme.buttonBorderBottomRight,
        ],
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: OdotGlassPalette.orchidMagenta,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: theme.primaryInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.secondaryInk,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: theme.secondaryInk,
            ),
          ],
        ),
      ),
    );
  }
}
