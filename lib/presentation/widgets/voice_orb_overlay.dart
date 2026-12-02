import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/voice/local_stt_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:odot/presentation/widgets/odot_logo_mark.dart';

/// Result returned when [VoiceOrbOverlay] dismisses.
@immutable
sealed class VoiceOverlayOutcome {
  const VoiceOverlayOutcome();
}

class VoiceTranscriptCaptured extends VoiceOverlayOutcome {
  const VoiceTranscriptCaptured(this.rawTranscript);
  final String rawTranscript;
}

class VoiceOverlayFailed extends VoiceOverlayOutcome {
  const VoiceOverlayFailed(this.failure);
  final SttFailure failure;
}

class VoiceOverlayCancelled extends VoiceOverlayOutcome {
  const VoiceOverlayCancelled();
}

/// Translucent glass Siri-style local voice capture bottom sheet.
class VoiceOrbOverlay extends ConsumerStatefulWidget {
  const VoiceOrbOverlay({super.key});

  static Future<VoiceOverlayOutcome> show(BuildContext context) async {
    final result = await showModalBottomSheet<VoiceOverlayOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => const VoiceOrbOverlay(),
    );
    return result ?? const VoiceOverlayCancelled();
  }

  @override
  ConsumerState<VoiceOrbOverlay> createState() => _VoiceOrbOverlayState();
}

class _VoiceOrbOverlayState extends ConsumerState<VoiceOrbOverlay>
    with SingleTickerProviderStateMixin {
  String _partialTranscript = '';
  double _soundLevel = 0.0;
  bool _isListening = false;
  bool _isClosed = false;
  bool _isFinishing = false;
  late final LocalSttService _sttService;
  late final AnimationController _autoFinishController;

  @override
  void initState() {
    super.initState();
    _sttService = ref.read(localSttServiceProvider);
    _autoFinishController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isClosed) {
        _beginListening();
      }
    });
  }

  @override
  void dispose() {
    final shouldCancel = !_isClosed;
    _isClosed = true;
    _autoFinishController.dispose();
    if (shouldCancel) {
      _sttService.cancelListening();
    }
    super.dispose();
  }

  Future<void> _beginListening() async {
    if (!mounted || _isClosed) return;
    setState(() => _isListening = true);

    final started = await _sttService.startListening(
      onPartialResult: (partial) {
        if (!mounted || _isClosed) return;
        setState(() {
          _partialTranscript = partial;
        });
        if (partial.trim().isNotEmpty &&
            !MediaQuery.disableAnimationsOf(context)) {
          _autoFinishController.forward(from: 0.0);
        } else {
          _autoFinishController.stop();
        }
      },
      onFinalResult: (finalText) {
        if (finalText.trim().isEmpty) {
          _closeWith(const VoiceOverlayCancelled());
        } else {
          _closeWith(VoiceTranscriptCaptured(finalText));
        }
      },
      onSoundLevel: (level) {
        if (!mounted || _isClosed) return;
        setState(() => _soundLevel = level.clamp(0.0, 1.0));
      },
      onError: (failure) {
        _closeWith(VoiceOverlayFailed(failure));
      },
      onDone: () {
        if (!mounted || _isClosed) return;
        if (_partialTranscript.trim().isNotEmpty) {
          _closeWith(VoiceTranscriptCaptured(_partialTranscript));
        } else {
          setState(() => _isListening = false);
        }
      },
    );

    if (_isClosed || !mounted) {
      if (started) {
        await _sttService.cancelListening();
      }
      return;
    }

    if (!started) {
      setState(() => _isListening = false);
    }
  }

  Future<void> _finishTap() async {
    if (_isClosed || _isFinishing) return;
    _isFinishing = true;
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    try {
      await _sttService.stopListening();
      if (!mounted || _isClosed) return;
      if (_partialTranscript.trim().isNotEmpty) {
        _closeWith(VoiceTranscriptCaptured(_partialTranscript));
      } else {
        _closeWith(const VoiceOverlayCancelled());
      }
    } finally {
      _isFinishing = false;
    }
  }

  Future<void> _cancelTap() async {
    if (_isClosed) return;
    unawaited(ref.read(odotHapticsProvider).onCardTap());
    await _sttService.cancelListening();
    _closeWith(const VoiceOverlayCancelled());
  }

  void _closeWith(VoiceOverlayOutcome outcome) {
    if (_isClosed || !mounted) return;
    _isClosed = true;
    _autoFinishController.stop();
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(odotThemeExtensionProvider);
    final caps = ref.watch(deviceCapabilitiesProvider);
    final fontStyle = ref.watch(fontStyleProvider);
    final processor = ref.watch(logicalNoteProcessorProvider);

    final cleanedPreview = _partialTranscript.trim().isEmpty
        ? ''
        : processor.clean(_partialTranscript).cleanedText;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: OdotGlassSurface(
          key: const ValueKey('voice_orb_overlay'),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          blurSigma: 22,
          borderWidth: 1.2,
          capabilities: caps,
          baseTint: theme.sheetBackgroundTint,
          gradientColors: [
            OdotGlassPalette.royalPurple.withValues(alpha: 0.24),
            theme.cardGradientBottomRight,
          ],
          legacyFallbackColors: [
            theme.sheetBackgroundTint,
            theme.sheetBackgroundTint,
          ],
          borderColors: [
            OdotGlassPalette.orchidMagenta.withValues(alpha: 0.42),
            theme.cardBorderBottomRight,
          ],
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: theme.secondaryInk.withValues(alpha: 0.42),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Status pill
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _isListening
                          ? OdotGlassPalette.studioCrimson
                          : theme.secondaryInk,
                      boxShadow: _isListening
                          ? [
                              BoxShadow(
                                color: OdotGlassPalette.studioCrimson
                                    .withValues(alpha: 0.60),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isListening
                        ? 'Listening on-device...'
                        : 'Tap orb to speak',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.2,
                      color: theme.secondaryInk,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Reactive 76x76 Siri-style glowing orb
            Center(
              child: Semantics(
                button: true,
                label: 'Finish voice capture',
                child: GestureDetector(
                  key: const ValueKey('voice_orb_center_trigger'),
                  onTap: _isListening ? _finishTap : _beginListening,
                  child: _ReactiveVoiceOrb(
                    soundLevel: _soundLevel,
                    isListening: _isListening,
                    autoFinishProgress: _partialTranscript.trim().isNotEmpty
                        ? _autoFinishController
                        : null,
                    theme: theme,
                    capabilities: caps,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Live raw -> logical cleaned preview
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: OdotSpringCurve(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_partialTranscript.trim().isEmpty)
                    Text(
                      'Try: "Remind me to pick up my parcel after lunch"',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: theme.placeholderInk,
                      ),
                    )
                  else ...[
                    Text(
                      _partialTranscript,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: theme.secondaryInk.withValues(alpha: 0.72),
                      ),
                    ),
                    if (cleanedPreview.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        cleanedPreview,
                        key: const ValueKey('voice_cleaned_preview'),
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                          color: theme.primaryInk,
                          fontFamily: fontStyle.fontFamily,
                          fontFamilyFallback: fontStyle.fontFamilyFallback,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 26),

            // Translucent Cancel / Done controls
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('voice_cancel_button'),
                    onTap: _cancelTap,
                    child: OdotGlassSurface(
                      height: 48,
                      enableBlur: false,
                      capabilities: caps,
                      borderRadius: BorderRadius.circular(999),
                      gradientColors: [
                        theme.buttonFrostTopLeft,
                        theme.buttonFrostBottomRight,
                      ],
                      borderColors: [
                        theme.buttonBorderTopLeft,
                        theme.buttonBorderBottomRight,
                      ],
                      child: Center(
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: theme.primaryInk,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Done and insert voice note',
                    child: GestureDetector(
                      key: const ValueKey('voice_done_button'),
                      onTap: _finishTap,
                      child: OdotGlassSurface(
                        height: 48,
                        enableBlur: false,
                        capabilities: caps,
                        borderRadius: BorderRadius.circular(999),
                        baseTint: theme.donePillBaseTint,
                        gradientColors: [
                          theme.donePillTopLeft,
                          theme.donePillBottomRight,
                        ],
                        borderColors: [
                          theme.donePillBorderTopLeft,
                          theme.donePillBorderBottomRight,
                        ],
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_rounded,
                                size: 17,
                                color: theme.buttonInk,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Insert',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: theme.buttonInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReactiveVoiceOrb extends StatelessWidget {
  const _ReactiveVoiceOrb({
    required this.soundLevel,
    required this.isListening,
    this.autoFinishProgress,
    required this.theme,
    required this.capabilities,
  });

  final double soundLevel;
  final bool isListening;
  final Animation<double>? autoFinishProgress;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final outerScale = isListening ? 1.0 + (soundLevel * 0.44) : 1.0;
    final midScale = isListening ? 1.0 + (soundLevel * 0.28) : 1.0;
    final innerScale = isListening ? 1.0 + (soundLevel * 0.14) : 1.0;
    final ringCurve = reduceMotion ? Curves.linear : OdotSpringCurve();

    return SizedBox(
      width: 132,
      height: 132,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Outer Studio Crimson acoustic pulse ring (#E12222)
          AnimatedScale(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 140),
            curve: ringCurve,
            scale: outerScale,
            child: Container(
              width: 108,
              height: 108,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: OdotGlassPalette.studioCrimson.withValues(
                    alpha: isListening ? 0.22 + (soundLevel * 0.44) : 0.10,
                  ),
                  width: 1.4,
                ),
                gradient: RadialGradient(
                  colors: [
                    OdotGlassPalette.studioCrimson.withValues(
                      alpha: isListening ? 0.08 + (soundLevel * 0.12) : 0.02,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Middle Orchid Magenta specular pulse ring (#EC72F7)
          AnimatedScale(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 120),
            curve: ringCurve,
            scale: midScale,
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: OdotGlassPalette.orchidMagenta.withValues(
                    alpha: isListening ? 0.36 + (soundLevel * 0.38) : 0.18,
                  ),
                  width: 1.5,
                ),
                gradient: RadialGradient(
                  colors: [
                    OdotGlassPalette.orchidMagenta.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Inner Electric Violet harmonic ring (#8A38D9)
          AnimatedScale(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 105),
            curve: ringCurve,
            scale: innerScale,
            child: Container(
              width: 85,
              height: 85,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: OdotGlassPalette.electricViolet.withValues(
                    alpha: isListening ? 0.52 + (soundLevel * 0.30) : 0.26,
                  ),
                  width: 1.5,
                ),
              ),
            ),
          ),

          // 1.5s auto-finish progress ring after last detected speech
          if (isListening && autoFinishProgress != null && !reduceMotion)
            SizedBox(
              width: 84,
              height: 84,
              child: AnimatedBuilder(
                animation: autoFinishProgress!,
                builder: (context, _) {
                  final progress = autoFinishProgress!.value.clamp(0.0, 1.0);
                  if (progress <= 0.0) return const SizedBox.shrink();
                  return CircularProgressIndicator(
                    key: const ValueKey('voice_auto_finish_ring'),
                    value: progress,
                    strokeWidth: 2.2,
                    backgroundColor: Colors.transparent,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      OdotGlassPalette.orchidMagenta,
                    ),
                  );
                },
              ),
            ),

          // Center 76x76 frosted glass orb
          OdotGlassSurface(
            width: 76,
            height: 76,
            enableBlur: false,
            capabilities: capabilities,
            borderRadius: BorderRadius.circular(999),
            baseTint: OdotGlassPalette.obsidianNavy.withValues(alpha: 0.52),
            gradientColors: [
              OdotGlassPalette.royalPurple.withValues(alpha: 0.48),
              OdotGlassPalette.electricViolet.withValues(alpha: 0.34),
            ],
            borderColors: [
              OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.50),
              OdotGlassPalette.orchidMagenta.withValues(alpha: 0.68),
            ],
            borderWidth: 1.5,
            shadows: [
              BoxShadow(
                color: OdotGlassPalette.electricViolet.withValues(
                  alpha: isListening ? 0.38 : 0.16,
                ),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
            child: Center(
              child: Icon(
                isListening ? Icons.graphic_eq_rounded : Icons.mic_none_rounded,
                size: 30,
                color: OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.96),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
