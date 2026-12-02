import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/glass_surface.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/domain/models/profile_model.dart';
import 'package:odot/presentation/widgets/character_ring.dart';
import 'package:odot/presentation/widgets/todo_card_body.dart';

/// Deterministic UI modes of the single-card ODOT focus workflow.
enum OdotCardMode {
  /// State 1: Empty / Edit Mode (`Done` pill pinned above keyboard).
  edit,

  /// State 2: Committed Action Mode (`[Archive | ○ Go Live / ● Live | Trash]`).
  action,
}

/// Interactive fanned playing-card hand of frosted-glass ODOT note cards.
///
/// Renders up to 4 layered cards radiating from a bottom-center pivot
/// (`Alignment(0.0, 1.35)`). Supports horizontal left/right card-flapping with
/// spring physics to cycle profiles, direct corner-pip taps on peeking cards,
/// and smooth leveling to `0.0°` when entering Edit mode.
class OdotFannedCardDeck extends StatefulWidget {
  const OdotFannedCardDeck({
    super.key,
    required this.profiles,
    required this.activeProfile,
    required this.liveProfileIds,
    required this.mode,
    required this.theme,
    required this.capabilities,
    required this.fontStyle,
    required this.isLive,
    required this.isFocused,
    required this.textController,
    required this.focusNode,
    required this.onTextChanged,
    required this.onEnterEditMode,
    required this.onSelectProfile,
    this.todos = const [],
    this.onFlapThresholdCrossed,
    this.onSlideLeftDeleteProfile,
    this.onLongPressProfileBadge,
    this.onToggleShowCheckboxes,
    this.onToggleTodo,
    this.onDeleteTodo,
    this.onUpdateTodoText,
    this.onAddTodo,
    this.onOpenTimePicker,
    this.onRegisterFlushPendingEdits,
  });

  final List<ProfileModel> profiles;
  final ProfileModel activeProfile;
  final Set<int> liveProfileIds;
  final OdotCardMode mode;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final OdotFontStyle fontStyle;
  final bool isLive;
  final bool isFocused;
  final TextEditingController textController;
  final FocusNode focusNode;
  final ValueChanged<String> onTextChanged;
  final VoidCallback onEnterEditMode;
  final ValueChanged<int> onSelectProfile;
  final List<TodoItemModel> todos;
  final VoidCallback? onFlapThresholdCrossed;
  final VoidCallback? onSlideLeftDeleteProfile;
  final VoidCallback? onLongPressProfileBadge;
  final ValueChanged<bool>? onToggleShowCheckboxes;
  final ValueChanged<int>? onToggleTodo;
  final ValueChanged<int>? onDeleteTodo;
  final Future<void> Function(int todoId, String content)? onUpdateTodoText;
  final Future<TodoItemModel> Function(String content)? onAddTodo;
  final ValueChanged<TodoItemModel>? onOpenTimePicker;
  final ValueChanged<Future<void> Function()?>? onRegisterFlushPendingEdits;

  /// Resting tilt angle (`+2.2°`) of the front card in view/action mode.
  static const double frontRestingAngleRadians = 2.2 * math.pi / 180.0;

  /// Horizontal drag distance threshold (`72px`) to commit a card flap.
  static const double flapDistanceThreshold = 72.0;

  /// Horizontal fling velocity threshold (`450px/s`) to commit a card flap.
  static const double flapVelocityThreshold = 450.0;

  /// Drag-to-rotation multiplier around the bottom-center pivot.
  static const double dragAngleFactor = 0.0018;

  static const SpringDescription _flapSpring = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 22.0,
  );

  static const List<double> _backAnglesDeg = [-4.5, -9.0, -13.5];
  static const List<double> _backDx = [-14.0, -28.0, -42.0];
  static const List<double> _backDy = [-6.0, -12.0, -18.0];
  static const List<double> _backScales = [0.96, 0.92, 0.88];
  static const List<double> _backOpacities = [0.68, 0.52, 0.38];

  @override
  State<OdotFannedCardDeck> createState() => _OdotFannedCardDeckState();
}

class _OdotFannedCardDeckState extends State<OdotFannedCardDeck>
    with TickerProviderStateMixin {
  late final AnimationController _tiltController;
  late final AnimationController _dragSpringController;
  late final AnimationController _promoteController;

  double _dragDx = 0.0;
  bool _crossedThreshold = false;
  int _promoteDirection = 1; // +1 = from left/back, -1 = from right

  @override
  void initState() {
    super.initState();
    _tiltController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.mode == OdotCardMode.action ? 1.0 : 0.0,
    );
    _dragSpringController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        setState(() {
          _dragDx = _dragSpringController.value;
        });
      });
    _promoteController = AnimationController.unbounded(vsync: this)
      ..value = 0.0;
  }

  @override
  void didUpdateWidget(covariant OdotFannedCardDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (oldWidget.mode != widget.mode) {
      final target = widget.mode == OdotCardMode.action ? 1.0 : 0.0;
      if (widget.mode == OdotCardMode.edit) {
        _dragSpringController.stop();
        _promoteController.stop();
        _dragDx = 0.0;
        _crossedThreshold = false;
      }
      if (reduceMotion) {
        _tiltController.value = target;
      } else {
        _tiltController.animateTo(
          target,
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _tiltController.dispose();
    _dragSpringController.dispose();
    _promoteController.dispose();
    super.dispose();
  }

  double get _restingAngle =>
      _tiltController.value * OdotFannedCardDeck.frontRestingAngleRadians;

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (widget.mode != OdotCardMode.action) return;
    _dragSpringController.stop();
    _crossedThreshold = false;
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (widget.mode != OdotCardMode.action) return;
    setState(() {
      _dragDx += details.delta.dx;
    });
    if (!_crossedThreshold &&
        _dragDx.abs() > OdotFannedCardDeck.flapDistanceThreshold) {
      _crossedThreshold = true;
      widget.onFlapThresholdCrossed?.call();
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (widget.mode != OdotCardMode.action) return;
    final velocity = details.primaryVelocity ?? 0.0;
    final passedDistance =
        _dragDx.abs() > OdotFannedCardDeck.flapDistanceThreshold;
    final passedVelocity =
        velocity.abs() > OdotFannedCardDeck.flapVelocityThreshold;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (passedDistance || passedVelocity) {
      final slideRight =
          velocity.abs() > OdotFannedCardDeck.flapVelocityThreshold
              ? velocity > 0
              : _dragDx > 0;

      if (slideRight) {
        if (widget.profiles.length > 1) {
          if (!_crossedThreshold) {
            widget.onFlapThresholdCrossed?.call();
          }
          _commitFlap(
            step: 1,
            reduceMotion: reduceMotion,
          );
          return;
        }
      } else if (widget.onSlideLeftDeleteProfile != null) {
        if (!_crossedThreshold) {
          widget.onFlapThresholdCrossed?.call();
        }
        _dragSpringController.stop();
        setState(() {
          _dragDx = 0.0;
          _crossedThreshold = false;
          _promoteDirection = -1;
        });
        if (!reduceMotion && widget.profiles.length > 1) {
          final sim = SpringSimulation(
            OdotFannedCardDeck._flapSpring,
            1.0,
            0.0,
            0.0,
          );
          _promoteController.animateWith(sim);
        } else {
          _promoteController.value = 0.0;
        }
        widget.onSlideLeftDeleteProfile!();
        return;
      }
    }

    _crossedThreshold = false;
    if (reduceMotion || _dragDx.abs() < 0.5) {
      setState(() => _dragDx = 0.0);
      return;
    }

    final sim = SpringSimulation(
      OdotFannedCardDeck._flapSpring,
      _dragDx,
      0.0,
      velocity,
    );
    _dragSpringController.animateWith(sim);
  }

  void _handleHorizontalDragCancel() {
    if (_dragDx == 0.0) return;
    _crossedThreshold = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _dragDx = 0.0);
      return;
    }
    final sim = SpringSimulation(
      OdotFannedCardDeck._flapSpring,
      _dragDx,
      0.0,
      0.0,
    );
    _dragSpringController.animateWith(sim);
  }

  void _commitFlap({required int step, required bool reduceMotion}) {
    final profiles = widget.profiles;
    if (profiles.length <= 1) return;
    final currentIndex = math.max(
      0,
      profiles.indexWhere((p) => p.id == widget.activeProfile.id),
    );
    final nextIndex = (currentIndex + step + profiles.length) % profiles.length;
    final targetProfile = profiles[nextIndex];

    _dragSpringController.stop();
    setState(() {
      _dragDx = 0.0;
      _crossedThreshold = false;
      _promoteDirection = step >= 0 ? -1 : 1;
    });

    if (!reduceMotion) {
      final sim = SpringSimulation(
        OdotFannedCardDeck._flapSpring,
        1.0,
        0.0,
        0.0,
      );
      _promoteController.animateWith(sim);
    } else {
      _promoteController.value = 0.0;
    }

    widget.onSelectProfile(targetProfile.id);
  }

  void _handleCornerPipTap(int profileId) {
    if (profileId == widget.activeProfile.id) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _dragSpringController.stop();
    setState(() {
      _dragDx = 0.0;
      _crossedThreshold = false;
      _promoteDirection = -1;
    });
    if (!reduceMotion) {
      final sim = SpringSimulation(
        OdotFannedCardDeck._flapSpring,
        1.0,
        0.0,
        0.0,
      );
      _promoteController.animateWith(sim);
    } else {
      _promoteController.value = 0.0;
    }
    widget.onSelectProfile(profileId);
  }

  List<_DeckSlotData> _buildSlots() {
    final profiles = widget.profiles;
    final active = widget.activeProfile;

    if (profiles.length <= 1) {
      return [
        _DeckSlotData(
          slotIndex: 0,
          profile: active,
          isLive: widget.isLive || widget.liveProfileIds.contains(active.id),
          isGhost: false,
        ),
        for (var slot = 1; slot <= 3; slot++)
          _DeckSlotData(
            slotIndex: slot,
            profile: null,
            isLive: false,
            isGhost: true,
          ),
      ];
    }

    final activeIdx = math.max(
      0,
      profiles.indexWhere((p) => p.id == active.id),
    );
    final count = math.min(profiles.length, 4);
    return [
      for (var slot = 0; slot < count; slot++)
        () {
          final p = profiles[(activeIdx + slot) % profiles.length];
          return _DeckSlotData(
            slotIndex: slot,
            profile: p,
            isLive: slot == 0
                ? widget.isLive
                : widget.liveProfileIds.contains(p.id),
            isGhost: false,
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final slots = _buildSlots();

    return LayoutBuilder(
      key: const ValueKey('fanned_card_deck'),
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 350.0;
        final maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : 420.0;

        // Reserve left/top breathing room so peeking corner pips stay visible
        // inside phone viewports without clipping off the screen edge.
        final leftInset = math.min(44.0, math.max(20.0, maxW * 0.11));
        final rightInset = math.min(6.0, maxW * 0.02);
        final topInset = math.min(18.0, math.max(6.0, maxH * 0.035));
        final bottomInset = math.min(4.0, maxH * 0.01);

        final cardWidth = math.max(120.0, maxW - leftInset - rightInset);
        final cardHeight = math.max(120.0, maxH - topInset - bottomInset);

        return RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_tiltController, _promoteController]),
            builder: (context, _) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = slots.length - 1; i >= 1; i--)
                    _buildBackgroundSlot(
                      slot: slots[i],
                      leftInset: leftInset,
                      topInset: topInset,
                      cardWidth: cardWidth,
                      cardHeight: cardHeight,
                    ),
                  _buildFrontSlot(
                    slot: slots.first,
                    leftInset: leftInset,
                    topInset: topInset,
                    cardWidth: cardWidth,
                    cardHeight: cardHeight,
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBackgroundSlot({
    required _DeckSlotData slot,
    required double leftInset,
    required double topInset,
    required double cardWidth,
    required double cardHeight,
  }) {
    final idx = slot.slotIndex - 1; // 0..2
    final angleRad = OdotFannedCardDeck._backAnglesDeg[idx] * math.pi / 180.0;
    final targetDx = OdotFannedCardDeck._backDx[idx];
    final targetDy = OdotFannedCardDeck._backDy[idx];
    final scale = OdotFannedCardDeck._backScales[idx];
    final opacity = OdotFannedCardDeck._backOpacities[idx];

    // Compensate bottom-pivot rotation shift so the card's top-left corner
    // steps cleanly by `targetDx` (-14, -28, -42) without drifting off-screen.
    final px = cardWidth * 0.5;
    final vx = -scale * px;
    final vy = -(0.675 + 0.5 * scale) * cardHeight;
    final rx = vx * math.cos(angleRad) - vy * math.sin(angleRad);
    final shiftX = px + rx;
    final compDx = targetDx - shiftX;

    // Subtle tuck tightening when in Edit mode so the active card takes center stage.
    final editCompression = 1.0 - (1.0 - _tiltController.value) * 0.28;

    return Positioned(
      left: leftInset,
      top: topInset,
      width: cardWidth,
      height: cardHeight,
      child: Transform.translate(
        offset: Offset(compDx * editCompression, targetDy * editCompression),
        child: Transform.rotate(
          alignment: const Alignment(0.0, 1.35),
          angle: angleRad * editCompression,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: Opacity(
              opacity: opacity,
              child: _BackgroundDeckCard(
                key: ValueKey('fanned_card_slot_${slot.slotIndex}'),
                profile: slot.profile,
                isLive: slot.isLive,
                isGhost: slot.isGhost,
                theme: widget.theme,
                capabilities: widget.capabilities,
                onCornerPipTap: slot.isGhost || slot.profile == null
                    ? null
                    : () => _handleCornerPipTap(slot.profile!.id),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFrontSlot({
    required _DeckSlotData slot,
    required double leftInset,
    required double topInset,
    required double cardWidth,
    required double cardHeight,
  }) {
    final promoteValue = _promoteController.value;
    final promoteDx = _promoteDirection * 24.0 * promoteValue;
    final promoteAngle = _promoteDirection * (4.0 * math.pi / 180.0) * promoteValue;

    final effectiveDx = _dragDx + promoteDx;
    final totalAngle =
        _restingAngle + (_dragDx * OdotFannedCardDeck.dragAngleFactor) + promoteAngle;
    final dragLiftY = (_dragDx.abs() * 0.05).clamp(0.0, 14.0);

    return Positioned(
      left: leftInset,
      top: topInset,
      width: cardWidth,
      height: cardHeight,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart:
            widget.mode == OdotCardMode.action ? _handleHorizontalDragStart : null,
        onHorizontalDragUpdate:
            widget.mode == OdotCardMode.action ? _handleHorizontalDragUpdate : null,
        onHorizontalDragEnd:
            widget.mode == OdotCardMode.action ? _handleHorizontalDragEnd : null,
        onHorizontalDragCancel:
            widget.mode == OdotCardMode.action ? _handleHorizontalDragCancel : null,
        child: Transform.translate(
          offset: Offset(effectiveDx, dragLiftY),
          child: Transform.rotate(
            key: const ValueKey('fanned_front_card_transform'),
            alignment: widget.mode == OdotCardMode.action && _dragDx != 0.0
                ? Alignment.bottomCenter
                : const Alignment(0.0, 1.35),
            angle: totalAngle,
            child: _FrontDeckCard(
              profile: slot.profile ?? widget.activeProfile,
              isLive: slot.isLive,
              mode: widget.mode,
              isFocused: widget.isFocused,
              isDeleteDragArmed: widget.mode == OdotCardMode.action &&
                  _dragDx < -OdotFannedCardDeck.flapDistanceThreshold * 0.55,
              theme: widget.theme,
              capabilities: widget.capabilities,
              fontStyle: widget.fontStyle,
              todos: widget.todos,
              textController: widget.textController,
              focusNode: widget.focusNode,
              onTextChanged: widget.onTextChanged,
              onEnterEditMode: widget.onEnterEditMode,
              onLongPressProfileBadge: widget.onLongPressProfileBadge,
              onToggleShowCheckboxes: widget.onToggleShowCheckboxes,
              onToggleTodo: widget.onToggleTodo,
              onDeleteTodo: widget.onDeleteTodo,
              onUpdateTodoText: widget.onUpdateTodoText,
              onAddTodo: widget.onAddTodo,
              onOpenTimePicker: widget.onOpenTimePicker,
              onRegisterFlushPendingEdits: widget.onRegisterFlushPendingEdits,
            ),
          ),
        ),
      ),
    );
  }
}

class _DeckSlotData {
  const _DeckSlotData({
    required this.slotIndex,
    required this.profile,
    required this.isLive,
    required this.isGhost,
  });

  final int slotIndex;
  final ProfileModel? profile;
  final bool isLive;
  final bool isGhost;
}

class _BackgroundDeckCard extends StatelessWidget {
  const _BackgroundDeckCard({
    super.key,
    required this.profile,
    required this.isLive,
    required this.isGhost,
    required this.theme,
    required this.capabilities,
    this.onCornerPipTap,
  });

  final ProfileModel? profile;
  final bool isLive;
  final bool isGhost;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final VoidCallback? onCornerPipTap;

  @override
  Widget build(BuildContext context) {
    final borderColors = [
      OdotGlassPalette.electricViolet.withValues(alpha: isGhost ? 0.45 : 0.78),
      OdotGlassPalette.orchidMagenta.withValues(alpha: isGhost ? 0.38 : 0.72),
    ];

    final baseTint = theme.isLight
        ? theme.cardGradientTopLeft
        : OdotGlassPalette.obsidianNavy.withValues(alpha: isGhost ? 0.78 : 0.82);

    return OdotGlassSurface(
      borderRadius: BorderRadius.circular(28),
      blurSigma: 0,
      enableBlur: false,
      borderWidth: 1.2,
      capabilities: capabilities,
      baseTint: baseTint,
      gradientColors: [
        OdotGlassPalette.royalPurple.withValues(alpha: isGhost ? 0.12 : 0.20),
        OdotGlassPalette.obsidianNavy.withValues(alpha: theme.isLight ? 0.10 : 0.28),
      ],
      legacyFallbackColors: [
        theme.cardLegacyFallbackTop,
        theme.cardLegacyFallbackBottom,
      ],
      borderColors: borderColors,
      child: Stack(
        children: [
          const _TopGlassSheen(),
          if (!isGhost && profile != null)
            Positioned(
              top: 12,
              left: 2,
              child: GestureDetector(
                key: ValueKey('deck_corner_pip_${profile!.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: onCornerPipTap,
                child: SizedBox(
                  width: 14,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 84),
                    child: _CardCornerPip(
                      profileName: profile!.name,
                      isLive: isLive,
                      theme: theme,
                    ),
                  ),
                ),
              ),
            )
          else
            Positioned(
              top: 14,
              left: 4,
              child: _GhostCornerPip(theme: theme),
            ),
        ],
      ),
    );
  }
}

class _FrontDeckCard extends StatelessWidget {
  const _FrontDeckCard({
    required this.profile,
    required this.isLive,
    required this.mode,
    required this.isFocused,
    required this.isDeleteDragArmed,
    required this.theme,
    required this.capabilities,
    required this.fontStyle,
    required this.todos,
    required this.textController,
    required this.focusNode,
    required this.onTextChanged,
    required this.onEnterEditMode,
    this.onLongPressProfileBadge,
    this.onToggleShowCheckboxes,
    this.onToggleTodo,
    this.onDeleteTodo,
    this.onUpdateTodoText,
    this.onAddTodo,
    this.onOpenTimePicker,
    this.onRegisterFlushPendingEdits,
  });

  final ProfileModel profile;
  final bool isLive;
  final OdotCardMode mode;
  final bool isFocused;
  final bool isDeleteDragArmed;
  final OdotThemeExtension theme;
  final DeviceCapabilities capabilities;
  final OdotFontStyle fontStyle;
  final List<TodoItemModel> todos;
  final TextEditingController textController;
  final FocusNode focusNode;
  final ValueChanged<String> onTextChanged;
  final VoidCallback onEnterEditMode;
  final VoidCallback? onLongPressProfileBadge;
  final ValueChanged<bool>? onToggleShowCheckboxes;
  final ValueChanged<int>? onToggleTodo;
  final ValueChanged<int>? onDeleteTodo;
  final Future<void> Function(int todoId, String content)? onUpdateTodoText;
  final Future<TodoItemModel> Function(String content)? onAddTodo;
  final ValueChanged<TodoItemModel>? onOpenTimePicker;
  final ValueChanged<Future<void> Function()?>? onRegisterFlushPendingEdits;

  @override
  Widget build(BuildContext context) {
    final cardBorderColors = isDeleteDragArmed
        ? [
            OdotGlassPalette.studioCrimson.withValues(alpha: 0.85),
            OdotGlassPalette.studioCrimson.withValues(alpha: 0.55),
          ]
        : isFocused
            ? [
                theme.cardFocusBorder,
                OdotGlassPalette.orchidMagenta.withValues(alpha: 0.72),
              ]
            : [
                OdotGlassPalette.electricViolet,
                OdotGlassPalette.orchidMagenta,
              ];

    final secondaryColor = theme.isLight
        ? theme.secondaryInk
        : OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.76);

    return OdotGlassSurface(
      key: const ValueKey('hero_note_card'),
      borderRadius: BorderRadius.circular(28),
      blurSigma: theme.cardBlurSigma,
      borderWidth: isFocused || isDeleteDragArmed ? 1.4 : 1.2,
      capabilities: capabilities,
      baseTint: theme.isLight
          ? null
          : OdotGlassPalette.obsidianNavy.withValues(alpha: 0.80),
      gradientColors: theme.isLight
          ? [theme.cardGradientTopLeft, theme.cardGradientBottomRight]
          : [
              OdotGlassPalette.royalPurple.withValues(alpha: 0.14),
              OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.04),
            ],
      legacyFallbackColors: [
        theme.cardLegacyFallbackTop,
        theme.cardLegacyFallbackBottom,
      ],
      borderColors: cardBorderColors,
      shadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.34),
          blurRadius: 24,
          offset: const Offset(0, 12),
        ),
        BoxShadow(
          color: (isDeleteDragArmed
                  ? OdotGlassPalette.studioCrimson
                  : OdotGlassPalette.electricViolet)
              .withValues(alpha: 0.14),
          blurRadius: 18,
          spreadRadius: 0.5,
        ),
      ],
      child: Stack(
        children: [
          const _TopGlassSheen(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Playing-card top-left vertical corner index pip
                      // (long-press opens profile edit/delete controls).
                      SizedBox(
                        width: 24,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: GestureDetector(
                            key: const ValueKey('profile_badge_long_press_target'),
                            behavior: HitTestBehavior.opaque,
                            onLongPress: onLongPressProfileBadge,
                            child: _CardCornerPip(
                              key: ValueKey('deck_corner_pip_${profile.id}'),
                              profileName: profile.name,
                              isLive: isLive,
                              theme: theme,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Top-right card action area:
                            // View mode -> minimal Pencil icon button
                            // Edit mode -> compact ○ / ✓ Round Checkbox toggle chip
                            Align(
                              alignment: Alignment.centerRight,
                              child: mode == OdotCardMode.action
                                  ? _CardPencilButton(
                                      theme: theme,
                                      onTap: onEnterEditMode,
                                    )
                                  : _CardCheckboxToggleChip(
                                      enabled: profile.showCheckboxes,
                                      theme: theme,
                                      onTap: onToggleShowCheckboxes == null
                                          ? null
                                          : () => onToggleShowCheckboxes!(
                                                !profile.showCheckboxes,
                                              ),
                                    ),
                            ),
                            const SizedBox(height: 2),
                            Expanded(
                              child: TodoCardBody(
                                profileId: profile.id,
                                isEditMode: mode == OdotCardMode.edit,
                                showCheckboxes: profile.showCheckboxes,
                                todos: todos,
                                theme: theme,
                                fontStyle: fontStyle,
                                textController: textController,
                                focusNode: focusNode,
                                onTextChanged: onTextChanged,
                                onEnterEditMode: onEnterEditMode,
                                onToggleTodo: onToggleTodo ?? (_) {},
                                onDeleteTodo: onDeleteTodo ?? (_) {},
                                onOpenTimePicker: onOpenTimePicker,
                                onUpdateTodoText:
                                    onUpdateTodoText ?? (_, _) async {},
                                onAddTodo: onAddTodo ??
                                    (text) async => TodoItemModel(
                                          id: 0,
                                          profileId: profile.id,
                                          content: text,
                                          createdAt: DateTime.now(),
                                          updatedAt: DateTime.now(),
                                        ),
                                onRegisterFlushPendingEdits:
                                    onRegisterFlushPendingEdits ?? (_) {},
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  child: Row(
                    children: [
                      if (isDeleteDragArmed)
                        Text(
                          'Release to delete profile',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: OdotGlassPalette.studioCrimson
                                .withValues(alpha: 0.90),
                          ),
                        )
                      else if (isLive)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _DeckLiveDot(size: 7),
                            const SizedBox(width: 6),
                            Text(
                              'Pinned to lock screen',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: secondaryColor,
                              ),
                            ),
                          ],
                        )
                      else if (mode == OdotCardMode.action)
                        Text(
                          'Tap card to edit',
                          style: TextStyle(
                            fontSize: 12,
                            color: secondaryColor.withValues(alpha: 0.78),
                          ),
                        ),
                      const Spacer(),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: textController,
                        builder: (context, value, _) {
                          return CharacterRing(
                            characterCount: value.text.length,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardPencilButton extends StatelessWidget {
  const _CardPencilButton({
    required this.theme,
    required this.onTap,
  });

  final OdotThemeExtension theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink =
        theme.isLight ? theme.primaryInk : OdotGlassPalette.pureFrostWhite;
    return Semantics(
      button: true,
      label: 'Edit todos',
      child: GestureDetector(
        key: const ValueKey('card_pencil_button'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ink.withValues(alpha: 0.08),
            border: Border.all(
              color: ink.withValues(alpha: 0.16),
              width: 0.8,
            ),
          ),
          child: Icon(
            Icons.edit_outlined,
            size: 16,
            color: ink.withValues(alpha: 0.85),
          ),
        ),
      ),
    );
  }
}

class _CardCheckboxToggleChip extends StatelessWidget {
  const _CardCheckboxToggleChip({
    required this.enabled,
    required this.theme,
    required this.onTap,
  });

  final bool enabled;
  final OdotThemeExtension theme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink =
        theme.isLight ? theme.primaryInk : OdotGlassPalette.pureFrostWhite;
    return Semantics(
      button: true,
      toggled: enabled,
      label: enabled ? 'Disable round checkboxes' : 'Enable round checkboxes',
      child: GestureDetector(
        key: const ValueKey('card_checkbox_toggle_chip'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: enabled
                ? LinearGradient(
                    colors: [
                      OdotGlassPalette.royalPurple.withValues(alpha: 0.55),
                      OdotGlassPalette.orchidMagenta.withValues(alpha: 0.40),
                    ],
                  )
                : null,
            color: enabled ? null : ink.withValues(alpha: 0.07),
            border: Border.all(
              color: enabled
                  ? OdotGlassPalette.orchidMagenta.withValues(alpha: 0.65)
                  : ink.withValues(alpha: 0.18),
              width: 0.9,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                enabled ? '✓' : '○',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                  color: enabled
                      ? OdotGlassPalette.pureFrostWhite
                      : ink.withValues(alpha: 0.85),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'Todos',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: enabled
                      ? OdotGlassPalette.pureFrostWhite
                      : ink.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopGlassSheen extends StatelessWidget {
  const _TopGlassSheen();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 12,
      right: 12,
      height: 1.5,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(
              colors: [
                OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.04),
                OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.42),
                OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.04),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardCornerPip extends StatelessWidget {
  const _CardCornerPip({
    super.key,
    required this.profileName,
    required this.isLive,
    required this.theme,
  });

  final String profileName;
  final bool isLive;
  final OdotThemeExtension theme;

  @override
  Widget build(BuildContext context) {
    final trimmed = profileName.trim();
    final initial = trimmed.isEmpty ? 'O' : trimmed[0].toUpperCase();
    final labelColor =
        theme.isLight ? theme.primaryInk : OdotGlassPalette.pureFrostWhite;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          initial,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            height: 1.0,
            color: labelColor.withValues(alpha: 0.94),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isLive ? OdotGlassPalette.studioCrimson : null,
            gradient: isLive
                ? null
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      OdotGlassPalette.electricViolet,
                      OdotGlassPalette.orchidMagenta,
                    ],
                  ),
            boxShadow: isLive
                ? [
                    BoxShadow(
                      color:
                          OdotGlassPalette.studioCrimson.withValues(alpha: 0.65),
                      blurRadius: 5,
                      spreadRadius: 0.5,
                    ),
                  ]
                : null,
          ),
        ),
        const SizedBox(height: 6),
        Flexible(
          child: RotatedBox(
            quarterTurns: 3,
            child: Text(
              profileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: labelColor.withValues(alpha: 0.72),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GhostCornerPip extends StatelessWidget {
  const _GhostCornerPip({required this.theme});

  final OdotThemeExtension theme;

  @override
  Widget build(BuildContext context) {
    final ink = theme.isLight ? theme.secondaryInk : OdotGlassPalette.pureFrostWhite;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ink.withValues(alpha: 0.30),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: 2,
          height: 22,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: ink.withValues(alpha: 0.16),
          ),
        ),
      ],
    );
  }
}

class _DeckLiveDot extends StatelessWidget {
  const _DeckLiveDot({required this.size});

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
