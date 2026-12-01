import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/domain/models/note_model.dart';

/// Result reported by native `LiveSurfaceBridge` (`com.alldotstudios.odot/live_surface`).
enum LiveSurfaceStatus {
  activityKit,
  notificationFallback,
  permissionDenied,
  unavailable,
}

@immutable
class LiveSurfaceOutcome {
  const LiveSurfaceOutcome({
    required this.status,
    this.message,
    this._shown,
    this._mode,
    this._permission,
  });

  final LiveSurfaceStatus status;
  final String? message;
  final bool? _shown;
  final String? _mode;
  final String? _permission;

  bool get shown =>
      _shown ??
      (status == LiveSurfaceStatus.activityKit ||
          status == LiveSurfaceStatus.notificationFallback);

  String get mode =>
      _mode ??
      (status == LiveSurfaceStatus.activityKit
          ? 'activity_kit'
          : 'notification_fallback');

  String get permission =>
      _permission ??
      (status == LiveSurfaceStatus.permissionDenied ? 'denied' : 'authorized');

  bool get isPermissionDenied =>
      status == LiveSurfaceStatus.permissionDenied || permission == 'denied';
}

/// Platform abstraction for Lock Screen & Notification Center `● Live` glass
/// cards (iOS 16.1+ `ActivityKit`, iOS `UNUserNotificationCenter` +
/// `UNNotificationContentExtension`, and Android `OdotLiveNotificationService`).
abstract interface class LockScreenService {
  Future<LiveSurfaceOutcome> startOrUpdateLive(
    NoteModel note, {
    String profileName = 'Personal',
    String themeId = 'studio_obsidian',
    bool requestPermission = false,
  });

  Future<void> endLive();
  Future<void> openNotificationSettings();
  Future<void> openAppSettings();
  Future<bool> consumePendingStopLive();
  void setStopLiveListener(VoidCallback? listener);
  void dispose();
}

/// Production `MethodChannel('com.alldotstudios.odot/live_surface')` bridge.
class LiveSurfaceLockScreenService implements LockScreenService {
  LiveSurfaceLockScreenService({
    required this.capabilities,
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.alldotstudios.odot/live_surface';

  final DeviceCapabilities capabilities;
  final MethodChannel _channel;
  VoidCallback? _stopLiveListener;
  bool _handlerRegistered = false;

  @override
  void setStopLiveListener(VoidCallback? listener) {
    _stopLiveListener = listener;
    if (!_handlerRegistered) {
      _handlerRegistered = true;
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'stopLiveFromNotification') {
      final listener = _stopLiveListener;
      if (listener == null) return false;
      listener();
      return true;
    }
    return null;
  }

  @override
  Future<LiveSurfaceOutcome> startOrUpdateLive(
    NoteModel note, {
    String profileName = 'Personal',
    String themeId = 'studio_obsidian',
    bool requestPermission = false,
  }) async {
    if (kIsWeb) {
      return const LiveSurfaceOutcome(status: LiveSurfaceStatus.unavailable);
    }

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'startOrUpdateLive',
        <String, dynamic>{
          'noteText': note.content,
          'profileName': profileName,
          'themeId': themeId,
          'updatedAt': note.updatedAt.toUtc().toIso8601String(),
          'requestPermission': requestPermission,
        },
      );
      return _parseOutcome(result);
    } on MissingPluginException {
      return const LiveSurfaceOutcome(status: LiveSurfaceStatus.unavailable);
    } on PlatformException catch (e) {
      return LiveSurfaceOutcome(
        status: LiveSurfaceStatus.unavailable,
        message: e.message,
      );
    }
  }

  @override
  Future<void> endLive() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('endLive');
    } on MissingPluginException {
      // Safe no-op on desktop/test runners.
    } on PlatformException {
      // Ignore cleanup errors.
    }
  }

  @override
  Future<void> openNotificationSettings() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } on MissingPluginException {
      // Safe no-op on desktop/test runners.
    } on PlatformException {
      // Ignore unsupported errors.
    }
  }

  @override
  Future<void> openAppSettings() => openNotificationSettings();

  @override
  Future<bool> consumePendingStopLive() async {
    if (kIsWeb) return false;
    try {
      final pending = await _channel.invokeMethod<bool>(
        'consumePendingStopLive',
      );
      return pending ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  LiveSurfaceOutcome _parseOutcome(Map<String, dynamic>? map) {
    final permission = map?['permission'] as String?;
    final mode = map?['mode'] as String?;
    final shown = map?['shown'] as bool?;
    final rawStatus = map?['status'] as String?;
    final message = map?['message'] as String?;

    if (permission == 'denied' || rawStatus == 'permissionDenied') {
      return LiveSurfaceOutcome(
        status: LiveSurfaceStatus.permissionDenied,
        message: message ??
            'Enable notifications in Settings to pin Live notes to your Lock Screen.',
        shown: false,
        mode: mode ?? 'notification_fallback',
        permission: 'denied',
      );
    }

    if (rawStatus == 'activityKit' ||
        (mode == 'activity_kit' && (shown ?? true))) {
      return LiveSurfaceOutcome(
        status: LiveSurfaceStatus.activityKit,
        message: message,
        shown: shown ?? true,
        mode: 'activity_kit',
        permission: permission ?? 'authorized',
      );
    }

    if (rawStatus == 'notificationFallback' ||
        (mode == 'notification_fallback' && (shown ?? false))) {
      return LiveSurfaceOutcome(
        status: LiveSurfaceStatus.notificationFallback,
        message: message,
        shown: shown ?? true,
        mode: 'notification_fallback',
        permission: permission ?? 'authorized',
      );
    }

    return LiveSurfaceOutcome(
      status: LiveSurfaceStatus.unavailable,
      message: message,
      shown: false,
      mode: mode ?? 'notification_fallback',
      permission: permission ?? 'authorized',
    );
  }

  @override
  void dispose() {
    _stopLiveListener = null;
    if (_handlerRegistered) {
      _channel.setMethodCallHandler(null);
      _handlerRegistered = false;
    }
  }
}

/// In-memory stub implementation used in isolated unit/widget tests.
class StubLockScreenService implements LockScreenService {
  StubLockScreenService({
    required this.capabilities,
    this.nextOutcome = const LiveSurfaceOutcome(
      status: LiveSurfaceStatus.notificationFallback,
    ),
  });

  final DeviceCapabilities capabilities;
  LiveSurfaceOutcome nextOutcome;

  NoteModel? currentLiveNote;
  String? currentProfileName;
  String? currentThemeId;
  bool openedSettings = false;
  bool pendingStopLive = false;
  VoidCallback? _stopListener;

  @override
  Future<LiveSurfaceOutcome> startOrUpdateLive(
    NoteModel note, {
    String profileName = 'Personal',
    String themeId = 'studio_obsidian',
    bool requestPermission = false,
  }) async {
    if (nextOutcome.isPermissionDenied) {
      currentLiveNote = null;
      return nextOutcome;
    }
    currentLiveNote = note;
    currentProfileName = profileName;
    currentThemeId = themeId;
    return nextOutcome;
  }

  @override
  Future<void> endLive() async {
    currentLiveNote = null;
  }

  @override
  Future<void> openNotificationSettings() async {
    openedSettings = true;
  }

  @override
  Future<void> openAppSettings() => openNotificationSettings();

  @override
  Future<bool> consumePendingStopLive() async {
    final value = pendingStopLive;
    pendingStopLive = false;
    return value;
  }

  @override
  void setStopLiveListener(VoidCallback? listener) {
    _stopListener = listener;
  }

  void simulateStopLiveFromNotification() {
    _stopListener?.call();
  }

  @override
  void dispose() {
    _stopListener = null;
  }
}
