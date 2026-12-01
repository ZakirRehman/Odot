import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:odot/core/capabilities/platform_probe_stub.dart'
    if (dart.library.io) 'package:odot/core/capabilities/platform_probe_io.dart'
    as platform_probe;

/// Runtime capability profile used to protect frame rates on legacy devices
/// and gate OS-specific Lock Screen / Live Activity integrations.
@immutable
class DeviceCapabilities {
  const DeviceCapabilities({
    required this.isIOS,
    required this.isAndroid,
    required this.osMajorVersion,
    required this.osMinorVersion,
    required this.androidSdkInt,
    required this.ramMb,
    required this.supportsLiveBlur,
    required this.supportsLiveActivities,
    required this.supportsAppIntents,
    required this.reduceTransparency,
  });

  /// Modern device defaults suitable for tests or flagship phones.
  const DeviceCapabilities.modern({
    this.isIOS = false,
    this.isAndroid = true,
    this.osMajorVersion = 17,
    this.osMinorVersion = 0,
    this.androidSdkInt = 34,
    this.ramMb = 8192,
    this.supportsLiveBlur = true,
    this.supportsLiveActivities = false,
    this.supportsAppIntents = false,
    this.reduceTransparency = false,
  });

  /// Legacy / low-RAM device profile that disables live BackdropFilter shaders
  /// in favor of pre-blurred translucent gradient surfaces for 60 FPS stability.
  const DeviceCapabilities.legacy({
    this.isIOS = false,
    this.isAndroid = true,
    this.osMajorVersion = 10,
    this.osMinorVersion = 0,
    this.androidSdkInt = 24,
    this.ramMb = 2048,
    this.supportsLiveBlur = false,
    this.supportsLiveActivities = false,
    this.supportsAppIntents = false,
    this.reduceTransparency = false,
  });

  final bool isIOS;
  final bool isAndroid;
  final int osMajorVersion;
  final int osMinorVersion;
  final int androidSdkInt;
  final int ramMb;

  /// Whether real-time GPU `BackdropFilter` blur is safe at 60 FPS.
  /// Disabled on `< 3 GB` RAM, iOS `< 16.0`, Android `< 11 (API 30)`, or
  /// when OS "Reduce Transparency" is enabled.
  final bool supportsLiveBlur;

  /// Whether iOS `ActivityKit` Live Activities are available (`iOS >= 16.1`).
  final bool supportsLiveActivities;

  /// Whether iOS `AppIntents` Siri shortcuts are available (`iOS >= 16.0`).
  final bool supportsAppIntents;

  /// Mirrors OS accessibility "Reduce Transparency" preference.
  final bool reduceTransparency;

  /// Whether the optional Tier-2 local SLM enhancement (`4 GB+` RAM) is allowed.
  bool get supportsTier2Slm => ramMb >= 4096;

  DeviceCapabilities copyWith({
    bool? isIOS,
    bool? isAndroid,
    int? osMajorVersion,
    int? osMinorVersion,
    int? androidSdkInt,
    int? ramMb,
    bool? supportsLiveBlur,
    bool? supportsLiveActivities,
    bool? supportsAppIntents,
    bool? reduceTransparency,
  }) {
    return DeviceCapabilities(
      isIOS: isIOS ?? this.isIOS,
      isAndroid: isAndroid ?? this.isAndroid,
      osMajorVersion: osMajorVersion ?? this.osMajorVersion,
      osMinorVersion: osMinorVersion ?? this.osMinorVersion,
      androidSdkInt: androidSdkInt ?? this.androidSdkInt,
      ramMb: ramMb ?? this.ramMb,
      supportsLiveBlur: supportsLiveBlur ?? this.supportsLiveBlur,
      supportsLiveActivities:
          supportsLiveActivities ?? this.supportsLiveActivities,
      supportsAppIntents: supportsAppIntents ?? this.supportsAppIntents,
      reduceTransparency: reduceTransparency ?? this.reduceTransparency,
    );
  }

  /// Detects device OS version and approximate RAM capabilities safely.
  static Future<DeviceCapabilities> detect({
    DeviceInfoPlugin? deviceInfoPlugin,
  }) async {
    if (kIsWeb) {
      return const DeviceCapabilities.modern(
        isIOS: false,
        isAndroid: false,
        supportsLiveBlur: true,
      );
    }

    final plugin = deviceInfoPlugin ?? DeviceInfoPlugin();
    final accessibility =
        PlatformDispatcher.instance.accessibilityFeatures;
    final reduceTransparency = accessibility.highContrast;

    try {
      if (platform_probe.isIoIOS) {
        final iosInfo = await plugin.iosInfo;
        final parsed = _parseVersion(iosInfo.systemVersion);
        final major = parsed.$1;
        final minor = parsed.$2;
        final estimatedRamMb = _estimateIosRamMb(iosInfo.utsname.machine);

        final isModernIos = major >= 16;
        final supportsLiveActivities =
            major > 16 || (major == 16 && minor >= 1);
        final supportsLiveBlur =
            isModernIos && estimatedRamMb >= 3072 && !reduceTransparency;

        return DeviceCapabilities(
          isIOS: true,
          isAndroid: false,
          osMajorVersion: major,
          osMinorVersion: minor,
          androidSdkInt: 0,
          ramMb: estimatedRamMb,
          supportsLiveBlur: supportsLiveBlur,
          supportsLiveActivities: supportsLiveActivities,
          supportsAppIntents: isModernIos,
          reduceTransparency: reduceTransparency,
        );
      }

      if (platform_probe.isIoAndroid) {
        final androidInfo = await plugin.androidInfo;
        final sdkInt = androidInfo.version.sdkInt;
        final systemRamMb = await _readAndroidRamMb(androidInfo);
        final isLowRamDevice = androidInfo.isLowRamDevice;
        final isModernAndroid = sdkInt >= 30; // Android 11+
        final supportsLiveBlur =
            isModernAndroid &&
            !isLowRamDevice &&
            systemRamMb >= 3072 &&
            !reduceTransparency;

        return DeviceCapabilities(
          isIOS: false,
          isAndroid: true,
          osMajorVersion: sdkInt,
          osMinorVersion: 0,
          androidSdkInt: sdkInt,
          ramMb: systemRamMb,
          supportsLiveBlur: supportsLiveBlur,
          supportsLiveActivities: false,
          supportsAppIntents: false,
          reduceTransparency: reduceTransparency,
        );
      }
    } catch (_) {
      // Fall through to safe conservative baseline if platform inspection fails.
    }

    return DeviceCapabilities.modern(
      isIOS: platform_probe.isIoIOS,
      isAndroid: platform_probe.isIoAndroid,
      supportsLiveBlur: !reduceTransparency,
      reduceTransparency: reduceTransparency,
    );
  }

  static (int, int) _parseVersion(String version) {
    final parts = version.split('.');
    final major = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 15 : 15;
    final minor = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return (major, minor);
  }

  static int _estimateIosRamMb(String machine) {
    // Older iPhones capable of iOS 15 (6s, 7, 8, SE1, X) have <= 3 GB RAM.
    const legacyMachines = <String>{
      'iPhone8,1',
      'iPhone8,2',
      'iPhone8,4',
      'iPhone9,1',
      'iPhone9,2',
      'iPhone9,3',
      'iPhone9,4',
      'iPhone10,1',
      'iPhone10,2',
      'iPhone10,3',
      'iPhone10,4',
      'iPhone10,5',
      'iPhone10,6', // iPhone X (3 GB)
      'iPhone11,8', // iPhone XR (3 GB)
      'iPhone12,8', // iPhone SE 2nd gen (3 GB)
    };
    if (legacyMachines.contains(machine)) {
      return (machine == 'iPhone11,8' ||
              machine == 'iPhone10,3' ||
              machine == 'iPhone10,6' ||
              machine == 'iPhone12,8')
          ? 3072
          : 2048;
    }
    return 4096;
  }

  static Future<int> _readAndroidRamMb(AndroidDeviceInfo info) async {
    if (info.isLowRamDevice) {
      return 2048;
    }
    // device_info_plus >= 11 exposes physicalRamSize in MB on Android.
    final physicalMb = info.physicalRamSize;
    if (physicalMb > 0) {
      return physicalMb;
    }
    return info.version.sdkInt >= 30 ? 4096 : 2048;
  }
}
