import 'package:flutter/services.dart';

/// Semantic tactile haptic choreography for ODOT's single-card focus workflow.
class OdotHaptics {
  const OdotHaptics({required this.enabled});

  final bool enabled;

  /// Crisp lock-in confirmation when tapping `Done`.
  Future<void> onDoneCommit({bool Function()? isMounted}) async {
    if (!enabled) return;
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 55));
    if (isMounted != null && !isMounted()) return;
    await HapticFeedback.selectionClick();
  }

  /// Crisp double-tap when activating `● Live`, or single subtle light tick
  /// when turning `● Live` off. Tuned with `mediumImpact`/`selectionClick`/
  /// `lightImpact` so Android linear actuators stay sharp rather than buzzy.
  Future<void> onGoLiveActivated({
    required bool isLive,
    bool Function()? isMounted,
  }) async {
    if (!enabled) return;
    if (!isLive) {
      await HapticFeedback.lightImpact();
      return;
    }
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 65));
    if (isMounted != null && !isMounted()) return;
    await HapticFeedback.lightImpact();
  }

  /// Tactile confirmation when cleaned voice text lands into the active card.
  Future<void> onVoiceCommit() async {
    if (!enabled) return;
    await HapticFeedback.mediumImpact();
  }

  Future<void> onProfileSwitch() async {
    if (!enabled) return;
    await HapticFeedback.selectionClick();
  }

  Future<void> onCardTap() async {
    if (!enabled) return;
    await HapticFeedback.selectionClick();
  }
}
