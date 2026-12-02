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
import 'package:odot/domain/voice/logic_cleaner.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/platform_bridges/todo_scheduler_bridge.dart';
import 'package:odot/platform_bridges/voice_bridge_service.dart';
import 'package:odot/presentation/providers/theme_provider.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _FakeLocalSttService implements LocalSttService {
  ValueChanged<String>? _onPartial;
  ValueChanged<String>? _onFinal;
  ValueChanged<double>? _onSoundLevel;
  VoidCallback? _onDone;

  @override
  Future<void> preWarm() async {}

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
    _onDone = onDone;
    return true;
  }

  void emitPartial(String text, {double level = 0.7}) {
    _onSoundLevel?.call(level);
    _onPartial?.call(text);
  }

  void emitFinal(String text) {
    _onFinal?.call(text);
    _onDone?.call();
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}

  @override
  void dispose() {}
}

class _FakeSpeechToText extends Fake implements SpeechToText {
  void Function(SpeechRecognitionError errorNotification)? capturedErrorListener;
  void Function(String status)? capturedStatusListener;
  void Function(SpeechRecognitionResult result)? capturedResultListener;

  int listenCalls = 0;
  int cancelCalls = 0;
  Duration? lastPauseFor;
  bool currentlyListening = false;

  @override
  Future<bool> get hasPermission async => true;

  @override
  bool get isListening => currentlyListening;

  @override
  Future<bool> initialize({
    void Function(SpeechRecognitionError errorNotification)? onError,
    void Function(String status)? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async {
    capturedErrorListener = onError;
    capturedStatusListener = onStatus;
    return true;
  }

  @override
  Future<dynamic> listen({
    void Function(SpeechRecognitionResult result)? onResult,
    Duration? listenFor,
    Duration? pauseFor,
    String? localeId,
    void Function(double level)? onSoundLevelChange,
    dynamic cancelOnError = false,
    dynamic partialResults = true,
    dynamic onDevice = false,
    ListenMode listenMode = ListenMode.confirmation,
    dynamic sampleRate = 0,
    SpeechListenOptions? listenOptions,
  }) async {
    listenCalls++;
    lastPauseFor = listenOptions?.pauseFor ?? pauseFor;
    currentlyListening = true;
    capturedResultListener = onResult;
    return null;
  }

  @override
  Future<void> stop() async {
    currentlyListening = false;
  }

  @override
  Future<void> cancel() async {
    currentlyListening = false;
    cancelCalls++;
  }
}

void main() {
  const hapticsChannel = MethodChannel('com.alldotstudios.odot/haptics');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hapticsChannel, (_) async => null);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hapticsChannel, null);
  });

  Widget buildApp(
    AppDatabase database, {
    required _FakeLocalSttService stt,
    required StubVoiceBridgeService voiceBridge,
    required StubLockScreenService lockService,
    required StubHomeWidgetService widgetService,
    required StubTodoSchedulerBridge todoScheduler,
    bool deepLinkBypass = false,
    bool splashSeen = true,
  }) {
    return ProviderScope(
      overrides: [
        deviceCapabilitiesProvider
            .overrideWithValue(const DeviceCapabilities.modern()),
        appDatabaseProvider.overrideWithValue(database),
        localSttServiceProvider.overrideWithValue(stt),
        voiceBridgeServiceProvider.overrideWithValue(voiceBridge),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
        todoSchedulerBridgeProvider.overrideWithValue(todoScheduler),
        hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        hasSeenSplashOverrideProvider.overrideWithValue(splashSeen),
        deepLinkBypassSplashProvider.overrideWithValue(deepLinkBypass),
      ],
      child: const OdotApp(),
    );
  }

  Future<void> disposeApp(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(database.close);
  }

  test(
      '1. LogicCleaner extracts spoken times and splits multi-item commands into structured ParsedVoiceTodos',
      () {
    const cleaner = DeterministicLogicalNoteProcessor();

    final report = cleaner.clean('Remind me to submit the report at 4:30 PM');
    expect(report.todos, hasLength(1));
    expect(report.todos.first.title, 'Submit the report');
    expect(report.todos.first.scheduledHour, 16);
    expect(report.todos.first.scheduledMinute, 30);

    final morning = cleaner.clean('Buy milk tomorrow morning at 8 am');
    expect(morning.todos, hasLength(1));
    expect(morning.todos.first.title, 'Buy milk');
    expect(morning.todos.first.scheduledHour, 8);
    expect(morning.todos.first.scheduledMinute, 0);

    final multi = cleaner.clean(
      'First buy almond milk at 6 pm and second call Hamza at 7:15 pm',
    );
    expect(multi.todos, hasLength(2));
    expect(multi.todos[0].title, 'Buy almond milk');
    expect(multi.todos[0].scheduledHour, 18);
    expect(multi.todos[0].scheduledMinute, 0);
    expect(multi.todos[1].title, 'Call Hamza');
    expect(multi.todos[1].scheduledHour, 19);
    expect(multi.todos[1].scheduledMinute, 15);
  });

  test(
      '2. SpeechToTextLocalSttService resets stale sessions, uses 2000ms pauseFor, auto-rearms once on empty no_match, and preserves partial words',
      () async {
    final fakeSpeech = _FakeSpeechToText()..currentlyListening = true;
    final stt = SpeechToTextLocalSttService(
      capabilities: const DeviceCapabilities.modern(),
      speechToText: fakeSpeech,
      onDeviceProbe: () async => false,
    );

    String? capturedFinal;
    SttFailure? capturedError;
    final started = await stt.startListening(
      onPartialResult: (_) {},
      onFinalResult: (text) => capturedFinal = text,
      onSoundLevel: (_) {},
      onError: (err) => capturedError = err,
    );

    expect(started, isTrue);
    expect(fakeSpeech.cancelCalls, 1);
    expect(fakeSpeech.listenCalls, 1);
    expect(fakeSpeech.lastPauseFor, const Duration(milliseconds: 2000));

    // Empty transient error_no_match -> auto-rearms seamlessly once without failing.
    fakeSpeech.capturedErrorListener!(
      SpeechRecognitionError('error_no_match', false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(capturedError, isNull);
    expect(fakeSpeech.listenCalls, 2);

    // Partial words captured followed by speech_timeout -> commits partial instead of losing speech.
    fakeSpeech.capturedResultListener!(
      SpeechRecognitionResult.init(
        const [SpeechRecognitionWords('Call Hamza at 7 pm', null, 0.9)],
        ResultType.partial,
      ),
    );
    fakeSpeech.capturedErrorListener!(
      SpeechRecognitionError('error_speech_timeout', true),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(capturedError, isNull);
    expect(capturedFinal, 'Call Hamza at 7 pm');
    stt.dispose();
  });

  testWidgets(
      '3. Voice Orb dictation splits multi-item spoken times into TodoItems, binds time pills, and schedules alarms',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() => NoteRepository(db).initialize());

    final stt = _FakeLocalSttService();
    final voiceBridge = StubVoiceBridgeService();
    final lockService =
        StubLockScreenService(capabilities: const DeviceCapabilities.modern());
    final widgetService = StubHomeWidgetService();
    final todoScheduler = StubTodoSchedulerBridge();

    await tester.pumpWidget(
      buildApp(
        db,
        stt: stt,
        voiceBridge: voiceBridge,
        lockService: lockService,
        widgetService: widgetService,
        todoScheduler: todoScheduler,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('voice_orb_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsOneWidget);

    stt.emitPartial(
      'First buy almond milk at 6 pm and second call Hamza at 7:15 pm',
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Tapping Insert commits live partial transcript immediately without waiting out 2000ms pause.
    await tester.tap(find.byKey(const ValueKey('voice_done_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);
    expect(find.text('Buy almond milk'), findsOneWidget);
    expect(find.text('Call Hamza'), findsOneWidget);
    expect(find.text('6:00 PM'), findsOneWidget);
    expect(find.text('7:15 PM'), findsOneWidget);

    final todos =
        await tester.runAsync(() => NoteRepository(db).getTodoItems(1));
    expect(todos, hasLength(2));
    expect(todos![0].content, 'Buy almond milk');
    expect(todos[0].scheduledHour, 18);
    expect(todos[0].scheduledMinute, 0);
    expect(todos[1].content, 'Call Hamza');
    expect(todos[1].scheduledHour, 19);
    expect(todos[1].scheduledMinute, 15);

    expect(todoScheduler.scheduledTodos, hasLength(2));
    final firstScheduled = todoScheduler.scheduledTodos[todos[0].id]!;
    final secondScheduled = todoScheduler.scheduledTodos[todos[1].id]!;
    expect(firstScheduled.todoTitle, 'Buy almond milk');
    expect(firstScheduled.hour, 18);
    expect(secondScheduled.todoTitle, 'Call Hamza');
    expect(secondScheduled.hour, 19);
    expect(secondScheduled.minute, 15);

    await disposeApp(tester, db);
  });

  testWidgets(
      '4. Background Siri/Assistant queue drains cleanly into Drift SQLite on launch and schedules notifications',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() => NoteRepository(db).initialize());

    final stt = _FakeLocalSttService();
    final voiceBridge = StubVoiceBridgeService()
      ..pendingVoiceQueue.addAll([
        'Remind me to submit the report at 4:30 PM',
        'Buy milk tomorrow morning at 8 am',
      ]);
    final lockService =
        StubLockScreenService(capabilities: const DeviceCapabilities.modern());
    final widgetService = StubHomeWidgetService();
    final todoScheduler = StubTodoSchedulerBridge();

    await tester.pumpWidget(
      buildApp(
        db,
        stt: stt,
        voiceBridge: voiceBridge,
        lockService: lockService,
        widgetService: widgetService,
        todoScheduler: todoScheduler,
        deepLinkBypass: true,
        splashSeen: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(voiceBridge.pendingVoiceQueue, isEmpty);
    expect(find.text('Submit the report'), findsOneWidget);
    expect(find.text('Buy milk'), findsOneWidget);
    expect(find.text('4:30 PM'), findsOneWidget);
    expect(find.text('8:00 AM'), findsOneWidget);

    final todos =
        await tester.runAsync(() => NoteRepository(db).getTodoItems(1));
    expect(todos, hasLength(2));
    expect(todos![0].scheduledHour, 16);
    expect(todos[0].scheduledMinute, 30);
    expect(todos[1].scheduledHour, 8);
    expect(todos[1].scheduledMinute, 0);

    expect(todoScheduler.scheduledTodos, hasLength(2));
    expect(
      todoScheduler.scheduledTodos.values.map((c) => c.todoTitle).toList(),
      containsAll(['Submit the report', 'Buy milk']),
    );

    await disposeApp(tester, db);
  });

  testWidgets(
      '5. Cold-start odot://voice deep link bypasses splash directly into VoiceOrbOverlay and Menu lists Siri & Voice Shortcuts',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() => NoteRepository(db).initialize());

    final stt = _FakeLocalSttService();
    final voiceBridge = StubVoiceBridgeService()
      ..pendingEvent = const LaunchVoiceOrbEvent();
    final lockService =
        StubLockScreenService(capabilities: const DeviceCapabilities.modern());
    final widgetService = StubHomeWidgetService();
    final todoScheduler = StubTodoSchedulerBridge();

    await tester.pumpWidget(
      buildApp(
        db,
        stt: stt,
        voiceBridge: voiceBridge,
        lockService: lockService,
        widgetService: widgetService,
        todoScheduler: todoScheduler,
        deepLinkBypass: true,
        splashSeen: false,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Splash was bypassed and VoiceOrbOverlay opened directly on cold start.
    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsOneWidget);

    // Dismiss VoiceOrbOverlay, then inspect Siri & Voice Shortcuts inside menu.
    await tester.tap(find.byKey(const ValueKey('voice_cancel_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('voice_orb_overlay')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('menu_button')));
    await tester.pumpAndSettle();

    final shortcutRow = find.byKey(const ValueKey('siri_voice_shortcuts_button'));
    await tester.ensureVisible(shortcutRow);
    await tester.tap(shortcutRow);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('siri_voice_shortcuts_dialog')),
      findsOneWidget,
    );
    expect(find.textContaining('Add a todo in ODOT'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('siri_shortcuts_done_button')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('siri_voice_shortcuts_dialog')),
      findsNothing,
    );

    await disposeApp(tester, db);
  });
}
