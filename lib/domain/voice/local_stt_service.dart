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
  Future<void> preWarm();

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

/// Low-latency wrapper around `speech_to_text` (`ListenMode.dictation`, `2.0s`
/// pause-for-finish, pre-warming, transient error auto-rearming, partial
/// preservation, and automatic fallback from on-device to standard dictation).
class SpeechToTextLocalSttService implements LocalSttService {
  SpeechToTextLocalSttService({
    required this.capabilities,
    SpeechToText? speechToText,
    Future<bool> Function()? onDeviceProbe,
  })  : _speech = speechToText ?? SpeechToText(),
        _onDeviceProbe = onDeviceProbe ?? _defaultOnDeviceProbe;

  final DeviceCapabilities capabilities;
  final SpeechToText _speech;
  final Future<bool> Function() _onDeviceProbe;

  bool _initialized = false;
  Future<bool>? _initInFlight;
  bool? _supportsOnDevice;
  bool _completed = false;
  bool _sessionActive = false;
  bool _usingOnDeviceAttempt = false;
  bool _retriedWithoutOnDevice = false;
  bool _transientRetryAttempted = false;
  String _latestTranscript = '';
  Timer? _silenceWatchdog;
  Timer? _notListeningFallback;

  ValueChanged<String>? _onPartial;
  ValueChanged<String>? _onFinal;
  ValueChanged<double>? _onSoundLevel;
  ValueChanged<SttFailure>? _onError;
  VoidCallback? _onDone;

  static const Duration _silenceDuration = Duration(milliseconds: 2000);

  static Future<bool> _defaultOnDeviceProbe() async => true;

  @override
  Future<void> preWarm() async {
    try {
      if (_initialized) {
        _supportsOnDevice ??= await _probeOnDeviceSupport();
        return;
      }
      final hasPerm = await _safeHasPermission();
      if (!hasPerm) return;
      final ok = await _ensureInitialized();
      if (ok) {
        _supportsOnDevice ??= await _probeOnDeviceSupport();
      }
    } catch (_) {
      // Pre-warming must never throw or block app startup/resume.
    }
  }

  Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    final inFlight = _initInFlight;
    if (inFlight != null) {
      return inFlight;
    }

    final future = _speech.initialize(
      onError: _handleSpeechError,
      onStatus: _handleSpeechStatus,
      options: [
        SpeechToText.androidNoBluetooth,
        SpeechToText.iosNoBluetooth,
      ],
    );
    _initInFlight = future;
    try {
      _initialized = await future;
      return _initialized;
    } finally {
      _initInFlight = null;
    }
  }

  Future<bool> _probeOnDeviceSupport() async {
    try {
      final supported = await _onDeviceProbe().timeout(
        const Duration(milliseconds: 450),
        onTimeout: () => false,
      );
      _supportsOnDevice = supported;
      return supported;
    } catch (_) {
      // Preserve best-effort attempt on platforms whose probe is unimplemented.
      _supportsOnDevice = false;
      return false;
    }
  }

  @override
  Future<bool> startListening({
    required ValueChanged<String> onPartialResult,
    required ValueChanged<String> onFinalResult,
    required ValueChanged<double> onSoundLevel,
    required ValueChanged<SttFailure> onError,
    VoidCallback? onDone,
  }) async {
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    _completed = false;
    _retriedWithoutOnDevice = false;
    _transientRetryAttempted = false;
    _latestTranscript = '';
    _onPartial = onPartialResult;
    _onFinal = onFinalResult;
    _onSoundLevel = onSoundLevel;
    _onError = onError;
    _onDone = onDone;

    try {
      await _ensureInitialized();

      if (!_initialized) {
        final hasPerm = await _safeHasPermission();
        _reportFailure(
          hasPerm
              ? const SttFailure(
                  reason: SttFailureReason.unavailable,
                  message: 'Speech recognition is currently unavailable.',
                )
              : const SttFailure(
                  reason: SttFailureReason.permissionDenied,
                  message:
                      'Microphone & speech permission needed for voice notes.',
                ),
        );
        return false;
      }

      // Guard against hung/stale recognizer sessions before every listen() call.
      if (_speech.isListening || _sessionActive) {
        await _safeCancelAfterError();
      }

      final useOnDevice = _supportsOnDevice ?? await _probeOnDeviceSupport();
      return await _startListenSession(useOnDevice: useOnDevice);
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
          message: 'Unable to start voice capture on this device.',
        ),
      );
      return false;
    }
  }

  Future<bool> _startListenSession({required bool useOnDevice}) async {
    _usingOnDeviceAttempt = useOnDevice;
    _sessionActive = true;
    try {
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
          onDevice: useOnDevice,
          listenMode: ListenMode.dictation,
          cancelOnError: false,
          autoPunctuation: true,
          enableHapticFeedback: true,
          pauseFor: _silenceDuration,
          listenFor: const Duration(seconds: 45),
        ),
      );
      return true;
    } on PlatformException catch (e) {
      if (useOnDevice &&
          !_retriedWithoutOnDevice &&
          _isOnDeviceRetryable('${e.code} ${e.message ?? ''}')) {
        _retriedWithoutOnDevice = true;
        _supportsOnDevice = false;
        await _safeCancelAfterError();
        return _startListenSession(useOnDevice: false);
      }
      rethrow;
    } on ListenFailedException catch (e) {
      if (useOnDevice &&
          !_retriedWithoutOnDevice &&
          _isOnDeviceRetryable(e.message ?? '')) {
        _retriedWithoutOnDevice = true;
        _supportsOnDevice = false;
        await _safeCancelAfterError();
        return _startListenSession(useOnDevice: false);
      }
      rethrow;
    }
  }

  bool _isOnDeviceRetryable(String raw) {
    final lower = raw.toLowerCase();
    return lower.contains('on_device') ||
        lower.contains('ondevice') ||
        lower.contains('on device') ||
        lower.contains('offline') ||
        lower.contains('language') ||
        lower.contains('not_available') ||
        lower.contains('not supported') ||
        lower.contains('listen_failed') ||
        lower.contains('recognizer');
  }

  Future<bool> _safeHasPermission() async {
    try {
      return await _speech.hasPermission;
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeCancelAfterError() async {
    _sessionActive = false;
    try {
      await _speech.cancel();
    } catch (_) {
      // Ignore cleanup errors on legacy speech engines.
    }
  }

  bool _isTransientSttError(String raw) {
    final lower = raw.toLowerCase();
    return lower.contains('no_match') ||
        lower.contains('speech_timeout') ||
        lower.contains('timeout') ||
        lower.contains('busy') ||
        lower.contains('audio') ||
        lower.contains('interrupt');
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
    _silenceWatchdog = Timer(_silenceDuration + const Duration(milliseconds: 250), () {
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

    // Automatic fallback to standard system dictation when on-device model is missing.
    if (_usingOnDeviceAttempt &&
        !_retriedWithoutOnDevice &&
        _latestTranscript.isEmpty &&
        _isOnDeviceRetryable(msg)) {
      _retriedWithoutOnDevice = true;
      _supportsOnDevice = false;
      unawaited(() async {
        await _safeCancelAfterError();
        if (_completed) return;
        try {
          await _startListenSession(useOnDevice: false);
        } catch (e) {
          _reportFailure(_classifyPlatformError('listen_failed', '$e'));
        }
      }());
      return;
    }

    // If we already captured words and hit a transient error/timeout/interruption,
    // preserve and commit them immediately instead of discarding the user's speech.
    if (_latestTranscript.isNotEmpty && _isTransientSttError(msg)) {
      _finalize(_latestTranscript);
      return;
    }

    // If no speech was captured yet and we hit a transient error (no_match,
    // speech_timeout, busy), seamlessly auto-rearm once.
    if (_latestTranscript.isEmpty &&
        !_transientRetryAttempted &&
        (msg.contains('no_match') ||
            msg.contains('speech_timeout') ||
            msg.contains('timeout') ||
            msg.contains('busy'))) {
      _transientRetryAttempted = true;
      unawaited(() async {
        await _safeCancelAfterError();
        if (_completed) return;
        try {
          await _startListenSession(useOnDevice: _usingOnDeviceAttempt);
        } catch (e) {
          _reportFailure(_classifyPlatformError('listen_failed', '$e'));
        }
      }());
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
      message: 'Speech recognition could not complete.',
    );
  }

  void _finalize(String transcript) {
    if (_completed) return;
    _completed = true;
    _sessionActive = false;
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    _onFinal?.call(transcript);
    _onDone?.call();
  }

  void _reportFailure(SttFailure failure) {
    if (_completed) return;
    _completed = true;
    _sessionActive = false;
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    _onError?.call(failure);
    _onDone?.call();
  }

  @override
  Future<void> stopListening() async {
    _silenceWatchdog?.cancel();
    _notListeningFallback?.cancel();
    _sessionActive = false;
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
    _sessionActive = false;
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
