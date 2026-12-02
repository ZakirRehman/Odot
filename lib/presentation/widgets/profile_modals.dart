import 'package:flutter/material.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/profile_model.dart';

/// Result returned by [showProfileEditDialog].
sealed class ProfileEditDialogResult {
  const ProfileEditDialogResult();
}

class ProfileEditSaved extends ProfileEditDialogResult {
  const ProfileEditSaved({
    required this.name,
    required this.themePreset,
    required this.showCheckboxes,
  });

  final String name;
  final OdotThemePreset themePreset;
  final bool showCheckboxes;
}

class ProfileEditDeleteRequested extends ProfileEditDialogResult {
  const ProfileEditDeleteRequested();
}

/// Clean frosted-glass modal for renaming a profile, choosing its accent
/// preset, toggling round checkboxes, or deleting it.
Future<ProfileEditDialogResult?> showProfileEditDialog(
  BuildContext context, {
  required ProfileModel profile,
  required OdotThemeExtension theme,
  required DeviceCapabilities capabilities,
}) {
  return showDialog<ProfileEditDialogResult>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => _ProfileEditDialog(
      profile: profile,
      theme: theme,
      capabilities: capabilities,
    ),
  );
}

/// Clean frosted-glass prompt shown when only 1 default profile remains and the
/// user attempts to delete it, offering to clear todos instead.
Future<bool?> showClearTodosPromptDialog(
  BuildContext context, {
  required String profileName,
  required OdotThemeExtension theme,
  required DeviceCapabilities capabilities,
}) {
  return showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: OdotGlassSurface(
        key: const ValueKey('clear_todos_prompt_dialog'),
        borderRadius: BorderRadius.circular(24),
        blurSigma: 24,
        borderWidth: 1.1,
        capabilities: capabilities,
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
              'Keep "$profileName"',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: theme.primaryInk,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your default profile stays active. Would you like to clear its current todos instead?',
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
                  key: const ValueKey('cancel_clear_todos_button'),
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: theme.secondaryInk),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('confirm_clear_todos_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: OdotGlassPalette.studioCrimson,
                    foregroundColor: OdotGlassPalette.pureFrostWhite,
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Clear Todos'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _ProfileEditDialog extends StatefulWidget {
  const _ProfileEditDialog({
    required this.profile,
    required this.theme,
    required this.capabilities,
  });

  final ProfileModel profile;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;

  @override
  State<_ProfileEditDialog> createState() => _ProfileEditDialogState();
}

class _ProfileEditDialogState extends State<_ProfileEditDialog> {
  late final TextEditingController _nameController;
  late OdotThemePreset _selectedPreset;
  late bool _showCheckboxes;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.name);
    _selectedPreset = widget.profile.themePreset;
    _showCheckboxes = widget.profile.showCheckboxes;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _save() {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(
      ProfileEditSaved(
        name: trimmed,
        themePreset: _selectedPreset,
        showCheckboxes: _showCheckboxes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final caps = widget.capabilities;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: OdotGlassSurface(
        key: const ValueKey('profile_edit_dialog'),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Edit Profile',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: theme.primaryInk,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('profile_edit_delete_button'),
                  tooltip: 'Delete profile',
                  onPressed: () => Navigator.of(context)
                      .pop(const ProfileEditDeleteRequested()),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: OdotGlassPalette.studioCrimson,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OdotGlassSurface(
              borderRadius: BorderRadius.circular(14),
              enableBlur: false,
              capabilities: caps,
              gradientColors: [
                theme.buttonFrostTopLeft,
                theme.buttonFrostBottomRight,
              ],
              borderColors: [
                OdotGlassPalette.electricViolet.withValues(alpha: 0.55),
                theme.buttonBorderBottomRight,
              ],
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: TextField(
                key: const ValueKey('edit_profile_name_field'),
                controller: _nameController,
                maxLength: 32,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) => _save(),
                style: TextStyle(fontSize: 15, color: theme.primaryInk),
                decoration: InputDecoration(
                  hintText: 'Profile name',
                  hintStyle: TextStyle(color: theme.placeholderInk),
                  counterText: '',
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'ACCENT THEME',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
                color: theme.secondaryInk,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final preset in OdotThemePreset.values) ...[
                  Expanded(
                    child: GestureDetector(
                      key: ValueKey('profile_edit_theme_${preset.id}'),
                      onTap: () => setState(() => _selectedPreset = preset),
                      child: Builder(
                        builder: (context) {
                          final preview = OdotThemeExtension.fromPreset(preset);
                          final selected = preset == _selectedPreset;
                          return Column(
                            children: [
                              OdotGlassSurface(
                                height: 38,
                                borderRadius: BorderRadius.circular(12),
                                enableBlur: false,
                                capabilities: caps,
                                gradientColors: [
                                  preview.canvasTop,
                                  Color.alphaBlend(
                                    preview.orbBottomRight,
                                    preview.canvasBottom,
                                  ),
                                ],
                                borderColors: selected
                                    ? [
                                        OdotGlassPalette.pureFrostWhite
                                            .withValues(alpha: 0.90),
                                        OdotGlassPalette.orchidMagenta
                                            .withValues(alpha: 0.90),
                                      ]
                                    : [
                                        theme.buttonBorderTopLeft,
                                        theme.buttonBorderBottomRight,
                                      ],
                                borderWidth: selected ? 1.8 : 1.0,
                                child: Center(
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        colors: [
                                          preview.orbTopLeft
                                              .withValues(alpha: 0.85),
                                          preview.orbBottomRight
                                              .withValues(alpha: 0.85),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                preset.label.split(' ').last,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: selected
                                      ? theme.primaryInk
                                      : theme.secondaryInk,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  if (preset != OdotThemePreset.values.last)
                    const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 14),
            GestureDetector(
              key: const ValueKey('profile_edit_checkboxes_toggle'),
              onTap: () => setState(() => _showCheckboxes = !_showCheckboxes),
              child: OdotGlassSurface(
                borderRadius: BorderRadius.circular(14),
                enableBlur: false,
                capabilities: caps,
                gradientColors: [
                  theme.buttonFrostTopLeft,
                  theme.buttonFrostBottomRight,
                ],
                borderColors: [
                  theme.buttonBorderTopLeft,
                  _showCheckboxes
                      ? OdotGlassPalette.orchidMagenta.withValues(alpha: 0.5)
                      : theme.buttonBorderBottomRight,
                ],
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Text(
                      _showCheckboxes ? '✓' : '○',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: _showCheckboxes
                            ? OdotGlassPalette.orchidMagenta
                            : theme.secondaryInk,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Round Checkboxes',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: theme.primaryInk,
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      value: _showCheckboxes,
                      onChanged: (val) =>
                          setState(() => _showCheckboxes = val),
                      activeThumbColor: OdotGlassPalette.pureFrostWhite,
                      activeTrackColor: OdotGlassPalette.electricViolet
                          .withValues(alpha: 0.72),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: theme.secondaryInk),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('profile_edit_save_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: OdotGlassPalette.electricViolet,
                    foregroundColor: OdotGlassPalette.pureFrostWhite,
                  ),
                  onPressed: _save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
