import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/voice/local_stt_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';
import 'package:odot/presentation/providers/note_providers.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/widgets/aurora_backdrop.dart';
import 'package:odot/presentation/widgets/character_ring.dart';
import 'package:odot/presentation/widgets/menu_bottom_sheet.dart';
import 'package:odot/presentation/widgets/odot_logo_mark.dart';
import 'package:odot/presentation/widgets/onboarding_glass_tour.dart';
import 'package:odot/presentation/widgets/voice_orb_overlay.dart';

/// Deterministic UI modes of the single-card ODOT focus workflow.
enum OdotCardMode {
  /// State 1: Empty / Edit Mode (`Done` pill pinned above keyboard).
  edit,

  /// State 2: Committed Action Mode (`[Archive | ○ Go Live / ● Live | Trash]`).
  action,
}

/// Primary single-card screen implementing ODOT's 3-state interaction flow.
class OdotMainScreen extends ConsumerStatefulWidget {
  const OdotMainScreen({super.key});

  @override
  ConsumerState<OdotMainScreen> createState() => _OdotMainScreenState();
}

/// Alias matching `odot_screen.dart` naming in the architecture doc.
typedef OdotScreen = OdotMainScreen;

class _OdotMainScreenState extends ConsumerState<OdotMainScreen>
    with WidgetsBindingObserver {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  OdotCardMode _mode = OdotCardMode.edit;
  int? _hydratedProfileId;
  bool _isDismissing = false;
  bool _isMutating = false;
  bool _donePressed = false;
  bool _trashPressed = false;
  bool _voiceOverlayOpen = false;
  Timer? _draftSaveDebounce;
  late final VoiceBridgeService _voiceBridge;
  late final LockScreenService _lockScreenService;
  late final LocalSttService _sttService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusNode.addListener(_handleFocusChange);
    _voiceBridge = ref.read(voiceBridgeServiceProvider);
    _voiceBridge.setListener(_handleVoiceBridgeEvent);
    _lockScreenService = ref.read(lockScreenServiceProvider);
    _lockScreenService.setStopLiveListener(_handleStopLiveFromNotification);
    _sttService = ref.read(localSttServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      unawaited(_sttService.preWarm());
      if (await _lockScreenService.consumePendingStopLive()) {
        if (!mounted) return;
        await ref.read(noteActionsProvider).stopLiveFromNotification();
      }
      if (!mounted) return;
      final pending = await _voiceBridge.consumePendingEvent();
      if (pending != null && mounted) {
        _handleVoiceBridgeEvent(pending);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceBridge.setListener(null);
    _lockScreenService.setStopLiveListener(null);
    _draftSaveDebounce?.cancel();
    _focusNode
      ..removeListener(_handleFocusChange)
      ..dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_draftSaveDebounce?.isActive ?? false) {
        _draftSaveDebounce?.cancel();
        if (mounted) {
          ref.read(noteActionsProvider).saveDraft(_textController.text);
        }
      }
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_sttService.preWarm());
      Future<void>(() async {
        if (!mounted) return;
        if (await _lockScreenService.consumePendingStopLive()) {
          if (!mounted) return;
          await ref.read(noteActionsProvider).stopLiveFromNotification();
        }
        if (!mounted) return;
        final pending = await _voiceBridge.consumePendingEvent();
        if (pending != null && mounted) {
          _handleVoiceBridgeEvent(pending);
        }
      });
    }
  }

  Future<void> _handleStopLiveFromNotification() async {
    if (!mounted) return;
    await ref.read(noteActionsProvider).stopLiveFromNotification();
  }

  void _handleFocusChange() {
    if (mounted) {
      setState(() {});
    }
  }

  void _hydrateFromNoteIfNeeded(
    int profileId,
    AsyncValue<NoteModel?> activeNoteAsync,
  ) {
    if (activeNoteAsync.isLoading || activeNoteAsync.hasError) return;
    final activeNote = activeNoteAsync.valueOrNull;
    if (activeNote != null && activeNote.profileId != profileId) return;
    if (_hydratedProfileId == profileId) return;
    _hydratedProfileId = profileId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final content = activeNote?.content ?? '';
      if (_textController.text != content) {
        _textController.text = content;
        _textController.selection = TextSelection.collapsed(
          offset: content.length,
        );
      }
      final hasText = content.trim().isNotEmpty;
      setState(() {
        _mode = hasText ? OdotCardMode.action : OdotCardMode.edit;
      });
    });
  }

  void _onTextChanged(String value) {
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      ref.read(noteActionsProvider).saveDraft(value);
    });
  }

  Future<void> _handleDoneTap() async {
    if (_isMutating || _isDismissing) return;
    final haptics = ref.read(odotHapticsProvider);
    final text = _textController.text;
    if (text.trim().isEmpty) {
      // Empty-note guard: never enter Action Mode with an empty note.
      unawaited(haptics.onCardTap());
      _focusNode.requestFocus();
      return;
    }

    _isMutating = true;
    _draftSaveDebounce?.cancel();
    _focusNode.unfocus();
    try {
      final committed = await ref.read(noteActionsProvider).commitNote(text);
      if (!mounted || committed == null) return;
      unawaited(haptics.onDoneCommit(isMounted: () => mounted));
      setState(() {
        _mode = OdotCardMode.action;
      });
    } finally {
      _isMutating = false;
    }
  }

  void _enterEditMode() {
    if (_isDismissing || _isMutating) return;
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    _textController.selection = TextSelection.collapsed(
      offset: _textController.text.length,
    );
    setState(() {
      _mode = OdotCardMode.edit;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _textController.selection = TextSelection.collapsed(
          offset: _textController.text.length,
        );
        _focusNode.requestFocus();
      }
    });
  }

  Future<void> _handleArchiveTap() async {
    if (_isDismissing || _isMutating || _mode != OdotCardMode.action) return;
    _draftSaveDebounce?.cancel();
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    _isMutating = true;
    setState(() => _isDismissing = true);

    try {
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;
      await ref.read(noteActionsProvider).archiveActiveNote();
      if (!mounted) return;

      _textController.clear();
      setState(() {
        _mode = OdotCardMode.edit;
      });
    } finally {
      _isMutating = false;
      if (mounted) {
        setState(() => _isDismissing = false);
      }
    }
  }

  Future<void> _handleTrashTap() async {
    if (_isDismissing || _isMutating || _mode != OdotCardMode.action) return;
    _draftSaveDebounce?.cancel();
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    _isMutating = true;
    setState(() => _isDismissing = true);

    try {
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;
      await ref.read(noteActionsProvider).trashActiveNote();
      if (!mounted) return;

      _textController.clear();
      setState(() {
        _mode = OdotCardMode.edit;
      });
    } finally {
      _isMutating = false;
      if (mounted) {
        setState(() => _isDismissing = false);
      }
    }
  }

  Future<void> _handleToggleLive() async {
    if (_isMutating || _isDismissing || _mode != OdotCardMode.action) return;
    _isMutating = true;
    _draftSaveDebounce?.cancel();
    final haptics = ref.read(odotHapticsProvider);
    try {
      final wasLive = ref.read(activeNoteStreamProvider).valueOrNull?.isLive ?? false;
      await ref.read(noteActionsProvider).toggleLive();
      if (!mounted) return;
      final nowLive =
          ref.read(activeNoteStreamProvider).valueOrNull?.isLive ?? !wasLive;
      unawaited(
        haptics.onGoLiveActivated(
          isLive: nowLive,
          isMounted: () => mounted,
        ),
      );
      final outcome = ref.read(liveSurfaceOutcomeProvider);
      if (outcome != null && outcome.isPermissionDenied) {
        _showGlassToast(
          outcome.message ??
              'Enable notifications in Settings to pin Live notes to your Lock Screen.',
          actionLabel: 'Settings',
          onAction: _lockScreenService.openNotificationSettings,
        );
      }
    } finally {
      _isMutating = false;
    }
  }

  Future<void> _handleVoiceBridgeEvent(VoiceBridgeEvent event) async {
    if (!mounted) return;
    switch (event) {
      case LaunchVoiceOrbEvent():
        await _handleVoiceOrbTap();
      case SiriCapturedNoteEvent(:final rawTranscript):
        await _commitCleanedVoiceTranscript(rawTranscript);
    }
  }

  Future<void> _handleVoiceOrbTap() async {
    if (_voiceOverlayOpen || !mounted) return;
    _voiceOverlayOpen = true;
    _focusNode.unfocus();
    unawaited(ref.read(odotHapticsProvider).onCardTap());

    try {
      final outcome = await VoiceOrbOverlay.show(context);
      if (!mounted) return;
      switch (outcome) {
        case VoiceTranscriptCaptured(:final rawTranscript):
          await _commitCleanedVoiceTranscript(rawTranscript);
        case VoiceOverlayFailed(:final failure):
          _showGlassToast(failure.message);
        case VoiceOverlayCancelled():
          break;
      }
    } finally {
      _voiceOverlayOpen = false;
    }
  }

  Future<void> _commitCleanedVoiceTranscript(String rawTranscript) async {
    _draftSaveDebounce?.cancel();
    final saved = await ref
        .read(noteActionsProvider)
        .commitVoiceTranscript(rawTranscript);
    if (!mounted) return;
    if (saved == null) {
      _showGlassToast('No actionable note text detected.');
      return;
    }

    _hydratedProfileId = saved.profileId;
    _textController.text = saved.content;
    _textController.selection = TextSelection.collapsed(
      offset: saved.content.length,
    );
    unawaited(ref.read(odotHapticsProvider).onVoiceCommit());
    setState(() {
      _mode = OdotCardMode.action;
    });

    final outcome = ref.read(liveSurfaceOutcomeProvider);
    if (outcome != null && outcome.isPermissionDenied) {
      _showGlassToast(
        outcome.message ??
            'Enable notifications in Settings to pin Live notes to your Lock Screen.',
        actionLabel: 'Settings',
        onAction: _lockScreenService.openNotificationSettings,
      );
    }
  }

  void _showGlassToast(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    final theme = ref.read(odotThemeExtensionProvider);
    final caps = ref.read(deviceCapabilitiesProvider);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          elevation: 0,
          backgroundColor: Colors.transparent,
          padding: EdgeInsets.zero,
          duration: Duration(seconds: actionLabel != null ? 5 : 3),
          content: OdotGlassSurface(
            borderRadius: BorderRadius.circular(18),
            blurSigma: 18,
            capabilities: caps,
            baseTint: theme.donePillBaseTint,
            gradientColors: [
              theme.donePillTopLeft,
              theme.donePillBottomRight,
            ],
            borderColors: [
              theme.donePillBorderTopLeft,
              theme.sheetBorderColor,
            ],
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: theme.buttonInk, fontSize: 13.5),
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(width: 10),
                  GestureDetector(
                    key: const ValueKey('toast_action_button'),
                    onTap: () {
                      messenger.hideCurrentSnackBar();
                      onAction();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: theme.buttonFrostTopLeft,
                        border: Border.all(
                          color: theme.buttonBorderTopLeft,
                          width: 0.9,
                        ),
                      ),
                      child: Text(
                        actionLabel,
                        style: TextStyle(
                          color: theme.buttonInk,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
  }

  Future<void> _openMenuSheet() async {
    _focusNode.unfocus();
    await OdotMenuSheet.show(
      context,
      onNoteRestored: (restored) {
        if (!mounted) return;
        _draftSaveDebounce?.cancel();
        _hydratedProfileId = restored.profileId;
        _textController.text = restored.content;
        _textController.selection = TextSelection.collapsed(
          offset: restored.content.length,
        );
        setState(() {
          _mode = OdotCardMode.action;
        });
      },
      onProfileSwitched: () {
        if (!mounted) return;
        unawaited(ref.read(odotHapticsProvider).onProfileSwitch());
        _draftSaveDebounce?.cancel();
        _hydratedProfileId = null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(odotThemeExtensionProvider);
    final caps = ref.watch(deviceCapabilitiesProvider);
    final fontStyle = ref.watch(fontStyleProvider);
    final wallpaperPath = ref.watch(wallpaperPathProvider);
    final profiles = ref.watch(profilesStreamProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final activeNoteAsync = ref.watch(activeNoteStreamProvider);
    final hasCompletedOnboarding =
        ref.watch(hasCompletedOnboardingAsyncProvider) ?? true;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    _hydrateFromNoteIfNeeded(activeProfile.id, activeNoteAsync);

    final activeNote = activeNoteAsync.valueOrNull;
    final isLive = activeNote?.isLive ?? false;
    final showMultiProfileName =
        profiles.length > 1 || activeProfile.name != 'Personal';

    return Stack(
      children: [
        Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: true,
          body: AuroraBackdrop(
        theme: theme,
        capabilities: caps,
        wallpaperPath: wallpaperPath,
        isActionMode: _mode == OdotCardMode.action,
        isLive: isLive,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const minLayoutHeight = 220.0;
              final needsScroll = constraints.maxHeight < minLayoutHeight;
              final targetHeight = math.max(constraints.maxHeight, minLayoutHeight);

              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: needsScroll
                    ? const ClampingScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                child: SizedBox(
                  height: targetHeight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Top Header (44dp)
                        SizedBox(
                          height: 44,
                          child: Row(
                            children: [
                              _CircularGlassButton(
                                key: const ValueKey('voice_orb_button'),
                                size: 36,
                                semanticsLabel: 'Voice note',
                                theme: theme,
                                capabilities: caps,
                                borderColors: [
                                  OdotGlassPalette.electricViolet
                                      .withValues(alpha: 0.65),
                                  theme.buttonBorderBottomRight,
                                ],
                                onTap: _handleVoiceOrbTap,
                                child: _VoiceOrbGlyph(
                                  color: theme.primaryInk,
                                  accent: OdotGlassPalette.orchidMagenta,
                                ),
                              ),
                              Expanded(
                                child: Center(
                                  child: GestureDetector(
                                    onTap: _openMenuSheet,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          OdotLogoMark(
                                            size: 18,
                                            isLive: isLive,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'odot',
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w600,
                                              letterSpacing: 0.3,
                                              color: theme.primaryInk,
                                            ),
                                          ),
                                          if (showMultiProfileName) ...[
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                  color:
                                                      theme.buttonFrostTopLeft,
                                                  border: Border.all(
                                                    color: theme
                                                        .buttonBorderTopLeft,
                                                    width: 0.8,
                                                  ),
                                                ),
                                                child: Text(
                                                  activeProfile.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: theme.secondaryInk,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              _CircularGlassButton(
                                key: const ValueKey('menu_button'),
                                size: 36,
                                semanticsLabel: 'Menu, themes and archive',
                                theme: theme,
                                capabilities: caps,
                                borderColors: [
                                  theme.buttonBorderTopLeft,
                                  theme.buttonBorderBottomRight,
                                ],
                                onTap: _openMenuSheet,
                                child: Icon(
                                  Icons.more_horiz_rounded,
                                  size: 20,
                                  color: theme.primaryInk,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Hero Frosted Note Card (Expanded)
                        Expanded(
                          child: AnimatedSlide(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeInOutCubic,
                            offset: _isDismissing
                                ? const Offset(0, -0.05)
                                : Offset.zero,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeInOutCubic,
                              opacity: _isDismissing ? 0.0 : 1.0,
                              child: _buildHeroCard(
                                theme: theme,
                                caps: caps,
                                fontStyle: fontStyle,
                                isLive: isLive,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        // Bottom Action Bar (Done Pill <-> 3-Control Action Bar)
                        SizedBox(
                          height: 54,
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 340),
                            switchInCurve: reduceMotion
                                ? Curves.linear
                                : OdotSpringCurve(),
                            switchOutCurve: Curves.easeOutCubic,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.14),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: _mode == OdotCardMode.edit
                                ? _buildDonePill(theme: theme, caps: caps)
                                : _buildActionBar(
                                    theme: theme,
                                    caps: caps,
                                    isLive: isLive,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
        if (!hasCompletedOnboarding)
          OnboardingGlassTour(
            theme: theme,
            capabilities: caps,
            onTapFeedback: () =>
                unawaited(ref.read(odotHapticsProvider).onCardTap()),
            onComplete: () => unawaited(
              ref.read(noteActionsProvider).setHasCompletedOnboarding(true),
            ),
          ),
      ],
    );
  }

  Widget _buildHeroCard({
    required OdotThemeExtension theme,
    required DeviceCapabilities caps,
    required OdotFontStyle fontStyle,
    required bool isLive,
  }) {
    final isFocused = _mode == OdotCardMode.edit && _focusNode.hasFocus;

    final cardBorderColors = isFocused
        ? [
            theme.cardFocusBorder,
            OdotGlassPalette.orchidMagenta.withValues(alpha: 0.42),
          ]
        : [
            theme.cardBorderTopLeft,
            theme.cardBorderBottomRight,
          ];

    final textStyle = TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: theme.primaryInk,
      fontFamily: fontStyle.fontFamily,
      fontFamilyFallback: fontStyle.fontFamilyFallback,
    );

    return OdotGlassSurface(
      key: const ValueKey('hero_note_card'),
      borderRadius: BorderRadius.circular(28),
      blurSigma: theme.cardBlurSigma,
      borderWidth: isFocused ? 1.4 : 1.1,
      capabilities: caps,
      gradientColors: [
        theme.cardGradientTopLeft,
        theme.cardGradientBottomRight,
      ],
      legacyFallbackColors: [
        theme.cardLegacyFallbackTop,
        theme.cardLegacyFallbackBottom,
      ],
      borderColors: cardBorderColors,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _mode == OdotCardMode.edit
                ? TextField(
                    key: const ValueKey('note_text_field'),
                    controller: _textController,
                    focusNode: _focusNode,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    textCapitalization: TextCapitalization.sentences,
                    cursorColor: OdotGlassPalette.orchidMagenta,
                    style: textStyle,
                    onChanged: _onTextChanged,
                    decoration: InputDecoration(
                      hintText: 'Start typing...',
                      hintStyle: textStyle.copyWith(
                        color: theme.placeholderInk,
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  )
                : Semantics(
                    button: true,
                    label: 'Edit active note',
                    child: GestureDetector(
                      key: const ValueKey('committed_note_tap_target'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _enterEditMode,
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const BouncingScrollPhysics(),
                        child: Text(
                          _textController.text,
                          style: textStyle,
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (isLive)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _LiveCrimsonDot(size: 7),
                    const SizedBox(width: 6),
                    Text(
                      'Pinned to lock screen',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: theme.secondaryInk,
                      ),
                    ),
                  ],
                )
              else if (_mode == OdotCardMode.action)
                Text(
                  'Tap card to edit',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.secondaryInk.withValues(alpha: 0.72),
                  ),
                ),
              const Spacer(),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _textController,
                builder: (context, value, _) {
                  return CharacterRing(characterCount: value.text.length);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDonePill({
    required OdotThemeExtension theme,
    required DeviceCapabilities caps,
  }) {
    return ValueListenableBuilder<TextEditingValue>(
      key: const ValueKey('done_pill_container'),
      valueListenable: _textController,
      builder: (context, value, _) {
        final hasText = value.text.trim().isNotEmpty;
        return GestureDetector(
          key: const ValueKey('done_button'),
          onTapDown: (_) => setState(() => _donePressed = true),
          onTapCancel: () => setState(() => _donePressed = false),
          onTapUp: (_) => setState(() => _donePressed = false),
          onTap: _handleDoneTap,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 90),
            scale: _donePressed ? 0.97 : 1.0,
            child: Semantics(
              button: true,
              label: 'Done writing note',
              child: OdotGlassSurface(
                height: 52,
                width: double.infinity,
                borderRadius: BorderRadius.circular(999),
                blurSigma: theme.controlBlurSigma,
                borderWidth: _donePressed ? 1.5 : 1.2,
                capabilities: caps,
                baseTint: theme.donePillBaseTint,
                gradientColors: [
                  theme.donePillTopLeft,
                  theme.donePillBottomRight,
                ],
                legacyFallbackColors: [
                  Color.alphaBlend(theme.donePillTopLeft, theme.donePillBaseTint),
                  Color.alphaBlend(
                    theme.donePillBottomRight,
                    theme.donePillBaseTint,
                  ),
                ],
                borderColors: _donePressed
                    ? [
                        OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.65),
                        OdotGlassPalette.orchidMagenta.withValues(alpha: 0.75),
                      ]
                    : [
                        theme.donePillBorderTopLeft,
                        theme.donePillBorderBottomRight,
                      ],
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Done',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1,
                          color: hasText
                              ? theme.buttonInk
                              : theme.buttonInk.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionBar({
    required OdotThemeExtension theme,
    required DeviceCapabilities caps,
    required bool isLive,
  }) {
    return Row(
      key: const ValueKey('action_bar'),
      children: [
        // 1. Archive Circle (54x54)
        _CircularGlassButton(
          key: const ValueKey('archive_button'),
          size: 54,
          semanticsLabel: 'Archive note',
          theme: theme,
          capabilities: caps,
          baseTint: OdotGlassPalette.obsidianNavy.withValues(
            alpha: theme.isLight ? 0.55 : 0.45,
          ),
          gradientColors: [
            OdotGlassPalette.royalPurple.withValues(alpha: 0.22),
            theme.buttonFrostBottomRight,
          ],
          borderColors: [
            OdotGlassPalette.electricViolet.withValues(alpha: 0.38),
            theme.buttonBorderBottomRight,
          ],
          onTap: _handleArchiveTap,
          child: Icon(
            Icons.archive_outlined,
            size: 21,
            color: theme.buttonInk.withValues(alpha: 0.90),
          ),
        ),
        const SizedBox(width: 12),

        // 2. Center ○ Go Live / ● Live Pill
        Expanded(
          child: GestureDetector(
            key: const ValueKey('go_live_button'),
            onTap: _handleToggleLive,
            child: Semantics(
              button: true,
              toggled: isLive,
              label: isLive
                  ? 'Live on lock screen, tap to turn off'
                  : 'Go Live on lock screen',
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutBack,
                child: OdotGlassSurface(
                  height: 54,
                  borderRadius: BorderRadius.circular(999),
                  blurSigma: isLive ? 20 : theme.controlBlurSigma,
                  borderWidth: isLive ? 1.3 : 1.1,
                  capabilities: caps,
                  baseTint: isLive ? theme.liveActiveBaseTint : null,
                  gradientColors: isLive
                      ? [theme.liveActiveTopLeft, theme.liveActiveBottomRight]
                      : [
                          theme.buttonFrostTopLeft,
                          theme.buttonFrostBottomRight,
                        ],
                  legacyFallbackColors: isLive
                      ? [
                          Color.alphaBlend(
                            theme.liveActiveTopLeft,
                            theme.liveActiveBaseTint,
                          ),
                          Color.alphaBlend(
                            theme.liveActiveBottomRight,
                            theme.liveActiveBaseTint,
                          ),
                        ]
                      : null,
                  borderColors: isLive
                      ? [
                          theme.liveActiveBorder,
                          OdotGlassPalette.orchidMagenta.withValues(alpha: 0.65),
                        ]
                      : [
                          theme.buttonBorderTopLeft,
                          theme.buttonBorderBottomRight,
                        ],
                  shadows: isLive
                      ? [
                          BoxShadow(
                            color: theme.liveActiveGlow,
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: isLive
                              ? Row(
                                  key: const ValueKey('live_active_label'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _LiveCrimsonDot(size: 10),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Live',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.1,
                                        color: theme.buttonInk,
                                      ),
                                    ),
                                  ],
                                )
                              : Row(
                                  key: const ValueKey('live_inactive_label'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: theme.primaryInk
                                              .withValues(alpha: 0.90),
                                          width: 1.8,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Go Live',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.1,
                                        color: theme.primaryInk
                                            .withValues(alpha: 0.92),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),

        // 3. Trash Circle (54x54)
        GestureDetector(
          key: const ValueKey('trash_button'),
          onTapDown: (_) => setState(() => _trashPressed = true),
          onTapCancel: () => setState(() => _trashPressed = false),
          onTapUp: (_) => setState(() => _trashPressed = false),
          onTap: _handleTrashTap,
          child: Semantics(
            button: true,
            label: 'Move note to trash',
            child: OdotGlassSurface(
              width: 54,
              height: 54,
              borderRadius: BorderRadius.circular(999),
              blurSigma: theme.controlBlurSigma,
              borderWidth: 1.1,
              capabilities: caps,
              baseTint: OdotGlassPalette.obsidianNavy.withValues(
                alpha: theme.isLight ? 0.55 : 0.45,
              ),
              gradientColors: [
                OdotGlassPalette.royalPurple.withValues(alpha: 0.22),
                theme.buttonFrostBottomRight,
              ],
              borderColors: [
                theme.buttonBorderTopLeft,
                OdotGlassPalette.orchidMagenta.withValues(alpha: 0.32),
              ],
              child: Center(
                child: Icon(
                  Icons.delete_outline_rounded,
                  size: 21,
                  color: _trashPressed
                      ? OdotGlassPalette.studioCrimson.withValues(alpha: 0.85)
                      : theme.buttonInk.withValues(alpha: 0.90),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CircularGlassButton extends StatelessWidget {
  const _CircularGlassButton({
    super.key,
    required this.size,
    required this.semanticsLabel,
    required this.theme,
    required this.capabilities,
    required this.borderColors,
    required this.onTap,
    required this.child,
    this.baseTint,
    this.gradientColors,
  });

  final double size;
  final String semanticsLabel;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final List<Color> borderColors;
  final VoidCallback onTap;
  final Widget child;
  final Color? baseTint;
  final List<Color>? gradientColors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: GestureDetector(
        onTap: onTap,
        child: OdotGlassSurface(
          width: size,
          height: size,
          borderRadius: BorderRadius.circular(999),
          blurSigma: theme.controlBlurSigma,
          borderWidth: 1.1,
          capabilities: capabilities,
          baseTint: baseTint,
          gradientColors: gradientColors ??
              [
                theme.buttonFrostTopLeft,
                theme.buttonFrostBottomRight,
              ],
          borderColors: borderColors,
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _LiveCrimsonDot extends StatelessWidget {
  const _LiveCrimsonDot({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: OdotGlassPalette.studioCrimson,
        boxShadow: [
          BoxShadow(
            color: OdotGlassPalette.studioCrimson.withValues(alpha: 0.55),
            blurRadius: 6,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}

class _VoiceOrbGlyph extends StatelessWidget {
  const _VoiceOrbGlyph({
    required this.color,
    required this.accent,
  });

  final Color color;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: CustomPaint(
        painter: _VoiceOrbPainter(color: color, accent: accent),
      ),
    );
  }
}

class _VoiceOrbPainter extends CustomPainter {
  const _VoiceOrbPainter({
    required this.color,
    required this.accent,
  });

  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = color.withValues(alpha: 0.78);
    canvas.drawCircle(center, size.width * 0.42, outerPaint);

    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = accent.withValues(alpha: 0.65);
    canvas.drawCircle(center, size.width * 0.25, innerPaint);

    final corePaint = Paint()..color = color.withValues(alpha: 0.92);
    canvas.drawCircle(center, size.width * 0.11, corePaint);
  }

  @override
  bool shouldRepaint(_VoiceOrbPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.accent != accent;
  }
}
