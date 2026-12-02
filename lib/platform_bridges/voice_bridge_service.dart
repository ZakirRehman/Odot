import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Events emitted by OS-level voice triggers (iOS Siri AppIntents & Android
/// Quick Settings Tile / deep-link intent).
@immutable
sealed class VoiceBridgeEvent {
  const VoiceBridgeEvent();
}

class LaunchVoiceOrbEvent extends VoiceBridgeEvent {
  const LaunchVoiceOrbEvent();
}

class SiriCapturedNoteEvent extends VoiceBridgeEvent {
  const SiriCapturedNoteEvent(this.rawTranscript);

  final String rawTranscript;
}

/// Platform MethodChannel bridge for `com.alldotstudios.odot/voice_bridge`.
abstract interface class VoiceBridgeService {
  Future<VoiceBridgeEvent?> consumePendingEvent();
  Future<List<String>> consumePendingVoiceQueue();
  Future<bool> canPinQuickSettingsTile();
  Future<bool> requestAddQuickSettingsTile();
  void setListener(ValueChanged<VoiceBridgeEvent>? listener);
  void dispose();
}

class MethodChannelVoiceBridgeService implements VoiceBridgeService {
  MethodChannelVoiceBridgeService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'com.alldotstudios.odot/voice_bridge';
  final MethodChannel _channel;
  ValueChanged<VoiceBridgeEvent>? _listener;
  bool _handlerRegistered = false;

  /// Non-destructively checks whether the app was cold-launched via `odot://voice`,
  /// `odot://open`, a Lock Screen control, widget, or Quick Settings tile.
  static Future<bool> peekHasPendingDeepLink({
    MethodChannel channel = const MethodChannel(_channelName),
  }) async {
    if (kIsWeb) return false;
    try {
      final result = await channel
          .invokeMethod<bool>('hasPendingDeepLink')
          .timeout(const Duration(milliseconds: 80), onTimeout: () => false);
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  void setListener(ValueChanged<VoiceBridgeEvent>? listener) {
    _listener = listener;
    if (!_handlerRegistered) {
      _handlerRegistered = true;
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  @override
  Future<VoiceBridgeEvent?> consumePendingEvent() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'consumePendingVoiceEvent',
      );
      return _parsePayload(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<List<String>> consumePendingVoiceQueue() async {
    try {
      final raw = await _channel.invokeListMethod<String>(
        'consumePendingVoiceQueue',
      );
      if (raw == null || raw.isEmpty) return const [];
      return raw
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  @override
  Future<bool> canPinQuickSettingsTile() async {
    try {
      return await _channel.invokeMethod<bool>('canPinQuickSettingsTile') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> requestAddQuickSettingsTile() async {
    try {
      return await _channel.invokeMethod<bool>(
            'requestAddQuickSettingsTile',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    final listener = _listener;
    if (listener == null) {
      return false;
    }
    switch (call.method) {
      case 'launchVoiceOrb':
        listener(const LaunchVoiceOrbEvent());
        return true;
      case 'siriCapturedNote':
        final args = call.arguments;
        if (args is Map) {
          final text = args['transcript'] as String?;
          if (text != null && text.trim().isNotEmpty) {
            listener(SiriCapturedNoteEvent(text));
            return true;
          }
        }
        return false;
      default:
        return null;
    }
  }

  VoiceBridgeEvent? _parsePayload(Map<String, dynamic>? map) {
    if (map == null) return null;
    final type = map['type'] as String?;
    if (type == 'launchVoiceOrb') {
      return const LaunchVoiceOrbEvent();
    }
    if (type == 'siriCapturedNote') {
      final text = map['transcript'] as String?;
      if (text != null && text.trim().isNotEmpty) {
        return SiriCapturedNoteEvent(text);
      }
    }
    return null;
  }

  @override
  void dispose() {
    _listener = null;
    if (_handlerRegistered) {
      _channel.setMethodCallHandler(null);
      _handlerRegistered = false;
    }
  }
}

/// No-op voice bridge for unit/widget tests unless overridden.
class StubVoiceBridgeService implements VoiceBridgeService {
  ValueChanged<VoiceBridgeEvent>? _listener;
  VoiceBridgeEvent? pendingEvent;
  final List<String> pendingVoiceQueue = <String>[];
  bool canPinTile = false;
  bool tilePinRequested = false;

  @override
  Future<VoiceBridgeEvent?> consumePendingEvent() async {
    final event = pendingEvent;
    pendingEvent = null;
    return event;
  }

  @override
  Future<List<String>> consumePendingVoiceQueue() async {
    if (pendingVoiceQueue.isEmpty) return const [];
    final drained = pendingVoiceQueue
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
    pendingVoiceQueue.clear();
    return drained;
  }

  @override
  Future<bool> canPinQuickSettingsTile() async => canPinTile;

  @override
  Future<bool> requestAddQuickSettingsTile() async {
    tilePinRequested = true;
    return canPinTile;
  }

  @override
  void setListener(ValueChanged<VoiceBridgeEvent>? listener) {
    _listener = listener;
  }

  void simulateEvent(VoiceBridgeEvent event) {
    _listener?.call(event);
  }

  @override
  void dispose() {
    _listener = null;
  }
}
