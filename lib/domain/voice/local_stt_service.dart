import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Structured failure reasons surfaced cleanly via a translucent glass toast.
enum SttFailureReason {
  permissionDenied,
  offlinePackMissing,
  unavailable,
}

@immutable
class SttFailure {
  const SttFailure({
    required this.reason,
    required this.message,
  });

  final SttFailureReason reason;
  final String message;
}

/// Abstract on-device speech-to-text service for production & deterministic tests.
abstract interface class LocalSttService {
  Future<bool> startListening({
    required ValueChanged<String> onPartialResult,
    required ValueChanged<String> onFinalResult,
    required ValueChanged<double> onSoundLevel,
    required ValueChanged<SttFailure> onError,
    VoidCallback? onDone,
  });

  Future<void> stopListening();
  Future<void> cancelListening();
  void dispose();
}

/// 100% on-device wrapper around `speech_to_text` (`onDevice: true`, `1.8s` pause).
class SpeechToTextLocalSttService implements LocalSttService {
  SpeechToTextLocalSttService({
    required this.capabilities,
    SpeechToText? speechToText,
  }) : _speech = speechToText ?? SpeechToText();

  final DeviceCapabilities capabilities;
  final SpeechToText _speech;

  bool _initialized = false;
  bool _completed = false;
  String _latestTranscript = '';
  Timer? _silenceWatchdog;
  Timer? _notListeningFallback;

  ValueChanged<String>? _onPartial;
  ValueChanged<String>? _onFinal;
  ValueChanged<double>? _onSoundLevel;
  ValueChanged<SttFailure>? _onError;
  VoidCallback? _onDone;

  static const Duration _silenceDuration = Duration(milliseconds: 1800);

  @override
  Future<bool> startListening({
    required ValueChanged<String> onPartialResult,
    required ValueChanged<String> onFinalResult,
    required ValueChanged<double> onSoundLevel,
    required ValueChanged<SttFailure> onError,
    VoidCallback? onDone,
  }) async {
    _completed = false;
    _latestTranscript = '';
    _onPartial = onPartialResult;
    _onFinal = onFinalResult;
    _onSoundLevel = onSoundLevel;
    _onError = onError;
    _onDone = onDone;

    try {
      if (!_initialized) {
        _initialized = await _speech.initialize(
          onError: _handleSpeechError,
          onStatus: _handleSpeechStatus,
          options: [
            SpeechToText.androidNoBluetooth,
            SpeechToText.iosNoBluetooth,
          ],
        );
      }

      if (!_initialized) {
        final hasPerm = await _safeHasPermission();
        _reportFailure(
          hasPerm
              ? const SttFailure(
                  reason: SttFailureReason.unavailable,
                  message: 'On-device speech recognition is unavailable.',
                )
              : const SttFailure(
                  reason: SttFailureReason.permissionDenied,
                  message:
                      'Microphone & speech permission needed for voice notes.',
                ),
        );
        return false;
      }

      if (_speech.isListening) {
        await _safeCancelAfterError();
      }

      await _speech.listen(
        onResult: _handleSpeechResult,
        onSoundLevelChange: (level) {
          if (_completed || !level.isFinite) return;
          // Normalize platform dB/RMS values into [0.0, 1.0].
          final normalized = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
          _onSoundLevel?.call(normalized);
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          onDevice: _shouldEnforceOnDeviceFlag(),
          listenMode: ListenMode.dictation,
          cancelOnError: false,
          pauseFor: _silenceDuration,
          listenFor: const Duration(seconds: 45),
        ),
      );
      return true;
    } on PlatformException catch (e) {
      await _safeCancelAfterError();
      _reportFailure(_classifyPlatformError(e.code, e.message));
      return false;
    } on ListenFailedException catch (e) {
      await _safeCancelAfterError();
      _reportFailure(_classifyPlatformError('listen_failed', e.message));
      return false;
    } catch (_) {
      await _safeCancelAfterError();
      _reportFailure(
        const SttFailure(
          reason: SttFailureReason.unavailable,
          message: 'Unable to start offline voice capture on this device.',
        ),
      );
      return false;
    }
  }

  /// Strictly requests on-device recognition (`onDevice: true`) on iOS and
  /// Android. Legacy Android (`< API 31`) uses `onDevice: true` when supported
  /// and catches unsupported errors gracefully without crashing.
  bool _shouldEnforceOnDeviceFlag() {
    if (capabilities.isIOS || capabilities.isAndroid) {
      return true;
    }
    return true;
  }

  Future<bool> _safeHasPermission() async {
    try {
      return await _speech.hasPermission;
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeCancelAfterError() async {
    try {
      await _speech.cancel();
    } catch (_) {
      // Ignore cleanup errors on legacy speech engines.
    }
  }

  void _handleSpeechResult(SpeechRecognitionResult result) {
    if (_completed) return;
    final words = result.recognizedWords.trim();
    if (words.isNotEmpty) {
      _latestTranscript = words;
      _onPartial?.call(words);
      _armSilenceWatchdog();
    }

    if (result.finalResult) {
      _finalize(words.isNotEmpty ? words : _latestTranscript);
    }
  }

  void _armSilenceWatchdog() {
    _silenceWatchdog?.cancel();
    _silenceWatchdog = Timer(_silenceDuration + const Duration(milliseconds: 350), () {
      if (!_completed && _latestTranscript.isNotEmpty) {
        stopListening();
      }
    });
  }

  void _handleSpeechStatus(String status) {
    if (_completed) return;
    if (status == 'done') {
      _notListeningFallback?.cancel();
      if (_latestTranscript.isNotEmpty) {
        _finalize(_latestTranscript);
      } else {
        _silenceWatchdog?.cancel();
        _completed = true;
        _onDone?.call();
      }
    } else if (status == 'notListening') {
      _notListeningFallback?.cancel();
      _notListeningFallback = Timer(const Duration(milliseconds: 300), () {
        if (_completed) return;
        if (_latestTranscript.isNotEmpty) {
          _finalize(_latestTranscript);
        } else {
          _silenceWatchdog?.cancel();
          _completed = true;
          _onDone?.call();
        }
      });
    }
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    if (_completed) return;
    final msg = error.errorMsg.toLowerCase();
    // If we already captured words and hit a timeout or audio interruption,
    // finalize gracefully so the spoken thought is never lost.
    if (_latestTranscript.isNotEmpty &&
        (msg.contains('timeout') ||
            msg.contains('no_match') ||
            msg.contains('audio') ||
            msg.contains('interrupt') ||
            msg.contains('busy'))) {
      _finalize(_latestTranscript);
      return;
    }

    _reportFailure(_classifyPlatformError(error.errorMsg, error.errorMsg));
  }

  SttFailure _classifyPlatformError(String code, String? message) {
    final lower = '$code ${message ?? ''}'.toLowerCase();
    if (lower.contains('permission') || lower.contains('denied')) {
      return const SttFailure(
        reason: SttFailureReason.permissionDenied,
        message: 'Microphone or speech recognition permission was denied.',
      );
    }
    if (lower.contains('on_device') ||
        lower.contains('ondevice') ||
        lower.contains('on device') ||
        lower.contains('not supported') ||
        lower.contains('language') ||
        lower.contains('offline') ||
        lower.contains('network') ||
        lower.contains('not_available') ||
        lower.contains('recognizer')) {
      return const SttFailure(
        reason: SttFailureReason.offlinePackMissing,
        message:
            'Offline speech pack unavailable. Download an on-device voice pack in OS settings.',
      );
    }
    if (lower.contains('audio') ||
        lower.contains('interrupt') ||
        lower.contains('busy')) {
      return const SttFailure(
        reason: SttFailureReason.unavailable,
        message: 'Audio session was interrupted. Tap the orb to resume.',
      );
    }
    if (lower.contains('no_match') || lower.contains('timeout')) {
      return const SttFailure(
        reason: SttFailureReason.unavailable,
        message: 'No speech detected. Tap the orb to try again.',
      );
    }
    return const SttFailure(
      reason: SttFailureReason.unavailable,
      message: 'On-device speech recognition could not complete.',
    );
  }

  void _finalize(String transcript) {
    if (_completed) return;
    _completed = true;
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    _onFinal?.call(transcript);
    _onDone?.call();
  }

  void _reportFailure(SttFailure failure) {
    if (_completed) return;
    _completed = true;
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    _onError?.call(failure);
    _onDone?.call();
  }

  @override
  Future<void> stopListening() async {
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {
      // Ignore stop errors on legacy hardware.
    }
    if (!_completed && _latestTranscript.isNotEmpty) {
      _finalize(_latestTranscript);
    }
  }

  @override
  Future<void> cancelListening() async {
    _completed = true;
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    try {
      await _speech.cancel();
    } catch (_) {
      // Ignore cancel errors.
    }
  }

  @override
  void dispose() {
    _completed = true;
    _silenceWatchdog?.cancel();
    _silenceWatchdog = null;
    _notListeningFallback?.cancel();
    _notListeningFallback = null;
    _onPartial = null;
    _onFinal = null;
    _onSoundLevel = null;
    _onError = null;
    _onDone = null;
    if (_speech.isListening) {
      unawaited(_safeCancelAfterError());
    }
  }
}
