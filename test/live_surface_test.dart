import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/domain/models/note_model.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LiveSurfaceLockScreenService', () {
    const channel = MethodChannel('com.alldotstudios.odot/live_surface_test');

    test('parses activityKit, notificationFallback, and permissionDenied outcomes',
        () async {
      final calls = <MethodCall>[];
      var nextStatus = 'activityKit';

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'startOrUpdateLive') {
          return <String, dynamic>{
            'status': nextStatus,
            if (nextStatus == 'permissionDenied')
              'message': 'Enable notifications in Settings.',
          };
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final service = LiveSurfaceLockScreenService(
        capabilities: const DeviceCapabilities.modern(),
        channel: channel,
      );
      addTearDown(service.dispose);

      final note = NoteModel(
        id: 1,
        profileId: 1,
        content: 'Buy coffee beans',
        status: NoteStatus.active,
        isLive: true,
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      );

      final resA = await service.startOrUpdateLive(
        note,
        profileName: 'Work',
        themeId: 'studio_frost',
        requestPermission: true,
      );
      expect(resA.status, LiveSurfaceStatus.activityKit);
      expect(calls.last.arguments['profileName'], 'Work');
      expect(calls.last.arguments['themeId'], 'studio_frost');

      nextStatus = 'notificationFallback';
      final resB = await service.startOrUpdateLive(note);
      expect(resB.status, LiveSurfaceStatus.notificationFallback);

      nextStatus = 'permissionDenied';
      final resDenied = await service.startOrUpdateLive(note);
      expect(resDenied.isPermissionDenied, isTrue);
      expect(resDenied.message, 'Enable notifications in Settings.');

      await service.endLive();
      await service.openNotificationSettings();
      await service.openAppSettings();
      expect(calls.map((c) => c.method), containsAll(['endLive', 'openNotificationSettings']));
    });

    test('parses structured shown/mode/permission payload from native LiveSurfaceBridge',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'startOrUpdateLive') {
          return <String, dynamic>{
            'shown': false,
            'mode': 'notification_fallback',
            'permission': 'denied',
            'message': 'Notifications are disabled.',
          };
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final service = LiveSurfaceLockScreenService(
        capabilities: const DeviceCapabilities.modern(),
        channel: channel,
      );
      addTearDown(service.dispose);

      final note = NoteModel(
        id: 1,
        profileId: 1,
        content: 'Lock screen test',
        status: NoteStatus.active,
        isLive: true,
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      );

      final deniedOutcome = await service.startOrUpdateLive(note, requestPermission: true);
      expect(deniedOutcome.isPermissionDenied, isTrue);
      expect(deniedOutcome.shown, isFalse);
      expect(deniedOutcome.mode, 'notification_fallback');
      expect(deniedOutcome.permission, 'denied');
      expect(deniedOutcome.message, 'Notifications are disabled.');
    });

    test('stopLiveFromNotification invokes listener only when attached', () async {
      final service = LiveSurfaceLockScreenService(
        capabilities: const DeviceCapabilities.modern(),
        channel: channel,
      );
      addTearDown(service.dispose);

      const codec = StandardMethodCodec();
      final unattachedResp = await TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(const MethodCall('stopLiveFromNotification')),
        (_) {},
      );
      expect(unattachedResp, isNull);

      var stopped = false;
      service.setStopLiveListener(() => stopped = true);

      final attachedResp = await TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(const MethodCall('stopLiveFromNotification')),
        (_) {},
      );
      expect(codec.decodeEnvelope(attachedResp!), isTrue);
      expect(stopped, isTrue);
    });
  });

  group('MethodChannelHomeWidgetService', () {
    const homeWidgetChannel = MethodChannel('home_widget');

    test('saves active note payload and triggers widget update', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(homeWidgetChannel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(homeWidgetChannel, null),
      );

      final service = MethodChannelHomeWidgetService();
      final note = NoteModel(
        id: 2,
        profileId: 1,
        content: 'Pick up parcel',
        status: NoteStatus.active,
        isLive: true,
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      );

      await service.syncActiveNote(
        note: note,
        profileName: 'Personal',
        themePreset: OdotThemePreset.studioObsidian,
        fontStyle: OdotFontStyle.sans,
      );

      expect(calls.any((c) => c.method == 'setAppGroupId'), isTrue);
      expect(
        calls.where((c) => c.method == 'saveWidgetData').length,
        greaterThanOrEqualTo(5),
      );
      final updateCall = calls.firstWhere((c) => c.method == 'updateWidget');
      expect(
        updateCall.arguments['qualifiedAndroidName'],
        'com.alldotstudios.odot.widget.OdotNoteWidgetProvider',
      );
      expect(updateCall.arguments['ios'], 'OdotNoteWidget');
    });
  });
}
