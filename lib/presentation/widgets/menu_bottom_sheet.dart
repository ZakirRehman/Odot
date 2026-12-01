import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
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
  final TextEditingController _profileNameController = TextEditingController();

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

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(odotThemeExtensionProvider);
    final caps = ref.watch(deviceCapabilitiesProvider);
    final profiles = ref.watch(profilesStreamProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final activeFont = ref.watch(fontStyleProvider);
    final autoGoLiveOnVoice = ref.watch(autoGoLiveOnVoiceProvider);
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

                // 3.5 Voice Preferences
                _SectionLabel(label: 'VOICE', theme: theme),
                const SizedBox(height: 10),
                _GlassToggleRow(
                  key: const ValueKey('auto_go_live_voice_toggle'),
                  title: 'Auto Go Live on Voice Note',
                  subtitle: 'Pin spoken notes directly to Lock Screen',
                  value: autoGoLiveOnVoice,
                  theme: theme,
                  capabilities: caps,
                  onChanged: (enabled) {
                    ref.read(noteActionsProvider).setAutoGoLiveOnVoice(enabled);
                  },
                ),
                const SizedBox(height: 22),

                // 4. Archive History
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
