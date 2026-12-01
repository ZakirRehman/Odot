import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/voice/local_stt_service.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

class _FakeLocalSttService implements LocalSttService {
  ValueChanged<String>? _onPartial;
  ValueChanged<String>? _onFinal;
  ValueChanged<double>? _onSoundLevel;
  ValueChanged<SttFailure>? _onError;
  VoidCallback? _onDone;

  SttFailure? failOnStartWith;
  bool cancelled = false;
  bool stopped = false;
  int preWarmCount = 0;

  @override
  Future<void> preWarm() async {
    preWarmCount++;
  }

  @override
  Future<bool> startListening({
    required ValueChanged<String> onPartialResult,
    required ValueChanged<String> onFinalResult,
    required ValueChanged<double> onSoundLevel,
    required ValueChanged<SttFailure> onError,
    VoidCallback? onDone,
  }) async {
    _onPartial = onPartialResult;
    _onFinal = onFinalResult;
    _onSoundLevel = onSoundLevel;
    _onError = onError;
    _onDone = onDone;

    if (failOnStartWith != null) {
      onError(failOnStartWith!);
      onDone?.call();
      return false;
    }
    return true;
  }

  void emitPartial(String text, {double level = 0.6}) {
    _onSoundLevel?.call(level);
    _onPartial?.call(text);
  }

  void emitFinal(String text) {
    _onFinal?.call(text);
    _onDone?.call();
  }

  void emitError(SttFailure failure) {
    _onError?.call(failure);
    _onDone?.call();
  }

  @override
  Future<void> stopListening() async {
    stopped = true;
  }

  @override
  Future<void> cancelListening() async {
    cancelled = true;
  }

  @override
  void dispose() {}
}

void main() {
  late AppDatabase db;
  late _FakeLocalSttService fakeStt;
  late StubVoiceBridgeService voiceBridge;
  late StubLockScreenService lockService;
  late StubHomeWidgetService widgetService;

  Widget buildApp({
    DeviceCapabilities capabilities = const DeviceCapabilities.modern(),
  }) {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    fakeStt = _FakeLocalSttService();
    voiceBridge = StubVoiceBridgeService();
    lockService = StubLockScreenService(capabilities: capabilities);
    widgetService = StubHomeWidgetService();

    return ProviderScope(
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(capabilities),
        appDatabaseProvider.overrideWithValue(db),
        localSttServiceProvider.overrideWithValue(fakeStt),
        voiceBridgeServiceProvider.overrideWithValue(voiceBridge),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
        hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        hasSeenSplashOverrideProvider.overrideWithValue(true),
      ],
      child: const OdotApp(),
    );
  }

  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(db.close);
  }

  testWidgets(
      'Voice Orb captures speech, previews cleaned note, and commits to Action Mode',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Open Voice Orb overlay
    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsOneWidget);

    // Emit partial spoken transcript
    fakeStt.emitPartial(
      'um hey o dot remind me to uh grab coffee beans please',
      level: 0.75,
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('voice_cleaned_preview')),
      findsOneWidget,
    );
    expect(find.text('Grab coffee beans'), findsOneWidget);
    expect(find.byKey(const ValueKey('voice_done_button')), findsOneWidget);
    expect(find.text('Insert'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.byKey(const ValueKey('voice_auto_finish_ring')),
      findsOneWidget,
    );

    // Finalize transcript -> updates main card & transitions to Action Mode
    fakeStt.emitFinal('um hey o dot remind me to uh grab coffee beans please');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);
    expect(find.text('Grab coffee beans'), findsOneWidget);
    expect(find.byKey(const ValueKey('go_live_button')), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);
    expect(widgetService.lastSyncedNote?.content, 'Grab coffee beans');

    await disposeApp(tester);
  });

  testWidgets(
      'Auto Go Live on Voice Note preference pins spoken notes automatically',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Enable Auto Go Live on Voice Note in '...' menu sheet
    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('auto_go_live_voice_toggle')));
    await tester.pumpAndSettle();

    // Close sheet by tapping barrier above sheet
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();

    // Capture voice note without saying "go live"
    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();
    fakeStt.emitFinal('oh dot make a note to pack charger');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Pack charger'), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('Pinned to lock screen'), findsOneWidget);
    expect(lockService.currentLiveNote?.content, 'Pack charger');

    await disposeApp(tester);
  });

  testWidgets(
      'Offline pack missing / denied permission shows glass toast safely on legacy devices',
      (tester) async {
    await tester.pumpWidget(
      buildApp(capabilities: const DeviceCapabilities.legacy()),
    );
    await tester.pumpAndSettle();

    fakeStt.failOnStartWith = const SttFailure(
      reason: SttFailureReason.offlinePackMissing,
      message: 'Offline speech pack unavailable on this device.',
    );

    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);
    expect(
      find.text('Offline speech pack unavailable on this device.'),
      findsOneWidget,
    );

    await disposeApp(tester);
  });

  testWidgets('OS Siri / Tile bridge events open voice orb or commit note',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    voiceBridge.simulateEvent(
      const SiriCapturedNoteEvent('hey odot remind me to call Alex go live'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Call Alex'), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
    expect(lockService.currentLiveNote?.content, 'Call Alex');

    // Quick Settings Tile / deep-link event opens VoiceOrbOverlay and tap-to-finish commits
    voiceBridge.simulateEvent(const LaunchVoiceOrbEvent());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsOneWidget);

    fakeStt.emitPartial('um add a note to water the fern', level: 0.8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.byKey(const ValueKey('voice_orb_center_trigger')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(fakeStt.stopped, isTrue);
    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);
    expect(find.text('Water the fern'), findsOneWidget);
    expect(find.byKey(const ValueKey('go_live_button')), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('Filler-only or empty voice transcript never enters Action Mode',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    voiceBridge.simulateEvent(
      const SiriCapturedNoteEvent('um hey odot please thanks'),
    );
    await tester.pumpAndSettle();

    expect(find.text('No actionable note text detected.'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.byKey(const ValueKey('go_live_button')), findsNothing);
    final active = await tester.runAsync(() => NoteRepository(db).getActiveNote(1));
    expect(active, isNull);

    await disposeApp(tester);
  });

  testWidgets('VoiceOverlay cancels cleanly when dismissed mid-startListening',
      (tester) async {
    final completer = Completer<bool>();
    final slowStt = _SlowStartSttService(completer.future);

    db = AppDatabase.forTesting(NativeDatabase.memory());
    voiceBridge = StubVoiceBridgeService();
    lockService = StubLockScreenService(capabilities: const DeviceCapabilities.modern());
    widgetService = StubHomeWidgetService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceCapabilitiesProvider
              .overrideWithValue(const DeviceCapabilities.modern()),
          appDatabaseProvider.overrideWithValue(db),
          localSttServiceProvider.overrideWithValue(slowStt),
          voiceBridgeServiceProvider.overrideWithValue(voiceBridge),
          lockScreenServiceProvider.overrideWithValue(lockService),
          homeWidgetServiceProvider.overrideWithValue(widgetService),
          hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
          hasSeenSplashOverrideProvider.overrideWithValue(true),
        ],
        child: const OdotApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('voice_cancel_button')));
    await tester.pumpAndSettle();

    completer.complete(true);
    await tester.pumpAndSettle();

    expect(slowStt.cancelled, isTrue);
    expect(tester.takeException(), isNull);

    await disposeApp(tester);
  });

  test('MethodChannelVoiceBridgeService does not ack when listener is null',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.alldotstudios.odot/voice_bridge_test');
    final service = MethodChannelVoiceBridgeService(channel: channel);
    service.setListener(null);

    final codec = const StandardMethodCodec();
    final response = await TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(const MethodCall('launchVoiceOrb')),
      (_) {},
    );
    // When no listener is attached, native call returns false so native store preserves it.
    expect(response, isNotNull);
    expect(codec.decodeEnvelope(response!), isFalse);

    service.dispose();
  });

  testWidgets('Audio session interruption and timeout show non-blocking glass toast',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Audio session interruption (e.g. phone call / alarm) with no words yet.
    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();
    fakeStt.emitError(
      const SttFailure(
        reason: SttFailureReason.unavailable,
        message: 'Audio session was interrupted. Tap the orb to resume.',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);
    expect(
      find.text('Audio session was interrupted. Tap the orb to resume.'),
      findsOneWidget,
    );

    // Silence timeout with no words detected.
    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();
    fakeStt.emitError(
      const SttFailure(
        reason: SttFailureReason.unavailable,
        message: 'No speech detected. Tap the orb to try again.',
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('No speech detected. Tap the orb to try again.'),
      findsOneWidget,
    );

    await disposeApp(tester);
  });

  testWidgets(
      'STT pre-warms on screen mount and resume, and Insert button commits immediately',
      (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(fakeStt.preWarmCount, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(fakeStt.preWarmCount, 2);

    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pumpAndSettle();
    fakeStt.emitPartial('first buy oat milk second call Alex', level: 0.7);
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byKey(const ValueKey('voice_done_button')));
    await tester.pumpAndSettle();

    expect(fakeStt.stopped, isTrue);
    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);
    expect(find.text('• Buy oat milk\n• Call Alex'), findsOneWidget);

    await disposeApp(tester);
  });
}

class _SlowStartSttService implements LocalSttService {
  _SlowStartSttService(this._startFuture);

  final Future<bool> _startFuture;
  bool cancelled = false;

  @override
  Future<void> preWarm() async {}

  @override
  Future<bool> startListening({
    required ValueChanged<String> onPartialResult,
    required ValueChanged<String> onFinalResult,
    required ValueChanged<double> onSoundLevel,
    required ValueChanged<SttFailure> onError,
    VoidCallback? onDone,
  }) =>
      _startFuture;

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {
    cancelled = true;
  }

  @override
  void dispose() {}
}
