import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/app.dart';
import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/core/theme/odot_palette.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/platform_bridges/home_widget_service.dart';
import 'package:odot/platform_bridges/lock_screen_service.dart';
import 'package:odot/platform_bridges/todo_scheduler_bridge.dart';
import 'package:odot/presentation/providers/note_providers.dart';
import 'package:odot/presentation/providers/theme_provider.dart';

void main() {
  late AppDatabase db;
  late StubLockScreenService lockService;
  late StubHomeWidgetService widgetService;
  late StubTodoSchedulerBridge todoScheduler;

  Widget buildApp(AppDatabase database) {
    lockService = StubLockScreenService(
      capabilities: const DeviceCapabilities.modern(),
    );
    widgetService = StubHomeWidgetService();
    todoScheduler = StubTodoSchedulerBridge();

    return ProviderScope(
      overrides: [
        deviceCapabilitiesProvider
            .overrideWithValue(const DeviceCapabilities.modern()),
        appDatabaseProvider.overrideWithValue(database),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
        todoSchedulerBridgeProvider.overrideWithValue(todoScheduler),
        hasCompletedOnboardingAsyncProvider.overrideWithValue(true),
        hasSeenSplashOverrideProvider.overrideWithValue(true),
      ],
      child: const OdotApp(),
    );
  }

  Future<void> disposeApp(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(database.close);
  }

  testWidgets(
      '1. Right-side small clock icon renders unset vs 8:30 AM pill, opens rolling wheel picker, sets and clears scheduled time',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    late int todoId;
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.updateProfileShowCheckboxes(1, true);
      final todo = await repo.addTodoItem(1, 'Morning run');
      todoId = todo.id;
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    // Unset state: compact 13px outline clock icon at 0.42 opacity inside 32x32 tap target.
    final clockFinder = find.byKey(ValueKey('todo_clock_button_$todoId'));
    expect(clockFinder, findsOneWidget);
    final unsetIcon = tester.widget<Icon>(
      find.descendant(of: clockFinder, matching: find.byType(Icon)),
    );
    expect(unsetIcon.size, 13);
    expect(
      unsetIcon.color,
      OdotGlassPalette.pureFrostWhite.withValues(alpha: 0.42),
    );

    // Tapping opens the iPhone alarm-style rolling wheel picker sheet.
    await tester.tap(clockFinder);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('alarm_wheel_sheet')), findsOneWidget);
    final picker = tester.widget<CupertinoDatePicker>(
      find.byKey(const ValueKey('alarm_wheel_picker')),
    );
    expect(picker.mode, CupertinoDatePickerMode.time);
    picker.onDateTimeChanged(DateTime(2026, 12, 2, 8, 30));

    // Tap Set -> persists 8:30 AM in Drift and renders compact pill.
    await tester.tap(find.byKey(const ValueKey('alarm_picker_set_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('alarm_wheel_sheet')), findsNothing);
    expect(find.text('8:30 AM'), findsOneWidget);

    final pillIcon = tester.widget<Icon>(
      find.descendant(of: clockFinder, matching: find.byType(Icon)),
    );
    expect(pillIcon.size, 11);
    final pillText = tester.widget<Text>(find.text('8:30 AM'));
    expect(pillText.style?.fontSize, 11);
    expect(pillText.style?.fontFeatures, contains(const FontFeature.tabularFigures()));

    var todos =
        await tester.runAsync(() => NoteRepository(db).getTodoItems(1));
    expect(todos!.first.scheduledHour, 8);
    expect(todos.first.scheduledMinute, 30);

    // Check off todo -> clock pill aligns cleanly to the left of the Delete icon.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_$todoId')));
    await tester.pumpAndSettle();

    final clockRight = tester.getTopRight(clockFinder).dx;
    final deleteLeft =
        tester.getTopLeft(find.byKey(ValueKey('todo_delete_$todoId'))).dx;
    expect(clockRight, lessThanOrEqualTo(deleteLeft));

    // Uncheck todo and tap time pill -> Clear removes scheduled time.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_$todoId')));
    await tester.pumpAndSettle();
    await tester.tap(clockFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('alarm_picker_clear_button')));
    await tester.pumpAndSettle();

    expect(find.text('8:30 AM'), findsNothing);
    todos = await tester.runAsync(() => NoteRepository(db).getTodoItems(1));
    expect(todos!.first.hasScheduledTime, isFalse);
    expect(todoScheduler.cancelledTodoIds, contains(todoId));

    await disposeApp(tester, db);
  });

  test(
      '2. Scheduling multiple timed todos on same profile assigns distinct non-colliding notification IDs',
      () async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    lockService =
        StubLockScreenService(capabilities: const DeviceCapabilities.modern());
    widgetService = StubHomeWidgetService();
    todoScheduler = StubTodoSchedulerBridge();

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        lockScreenServiceProvider.overrideWithValue(lockService),
        homeWidgetServiceProvider.overrideWithValue(widgetService),
        todoSchedulerBridgeProvider.overrideWithValue(todoScheduler),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    await container.read(profilesStreamProvider.future);
    await container.read(preferencesStreamProvider.future);

    final actions = container.read(noteActionsProvider);
    final first = await actions.addTodoItem('Standup sync');
    final second = await actions.addTodoItem('Call Hamza');
    final third = await actions.addTodoItem('Evening walk');

    await actions.setTodoScheduledTime(first.id, hour: 9, minute: 15);
    await actions.setTodoScheduledTime(second.id, hour: 17, minute: 0);
    await actions.setTodoScheduledTime(third.id, hour: 20, minute: 45);

    expect(todoScheduler.scheduledTodos.keys, hasLength(3));
    final iosIds = todoScheduler.scheduledTodos.values
        .map((s) => s.iosIdentifier)
        .toSet();
    final androidIds = todoScheduler.scheduledTodos.values
        .map((s) => s.androidNotificationId)
        .toSet();

    expect(iosIds, {
      'odot.todo.schedule.${first.id}',
      'odot.todo.schedule.${second.id}',
      'odot.todo.schedule.${third.id}',
    });
    expect(androidIds, hasLength(3));
    expect(
      todoScheduler.scheduledTodos[second.id]?.formattedTime,
      '5:00 PM',
    );
    expect(
      todoScheduler.scheduledTodos[second.id]?.todoTitle,
      'Call Hamza',
    );
  });

  testWidgets(
      '3. Triggering Go Live posts immediate live surface with scheduled times and arms per-todo alarms; turning Live OFF keeps alarms active',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    late int callTodoId;
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.updateProfileShowCheckboxes(1, true);
      final t1 = await repo.addTodoItem(1, 'Call Hamza');
      callTodoId = t1.id;
      await repo.setTodoScheduledTime(t1.id, hour: 17, minute: 0);
      await repo.addTodoItem(1, 'Buy coffee beans');
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    expect(find.text('Go Live'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Live'), findsOneWidget);
    expect(
      lockService.currentLiveNote?.content,
      '• Call Hamza — 5:00 PM\n• Buy coffee beans',
    );
    expect(
      widgetService.lastSyncedNote?.content,
      '• Call Hamza — 5:00 PM\n• Buy coffee beans',
    );
    expect(todoScheduler.scheduledTodos.containsKey(callTodoId), isTrue);
    expect(todoScheduler.scheduledTodos[callTodoId]?.hour, 17);
    expect(todoScheduler.scheduledTodos[callTodoId]?.minute, 0);

    // Turning Live OFF ends the persistent summary card but keeps timed todo alarm armed.
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Go Live'), findsOneWidget);
    expect(lockService.currentLiveNote, isNull);
    expect(todoScheduler.scheduledTodos.containsKey(callTodoId), isTrue);

    await disposeApp(tester, db);
  });

  testWidgets(
      '4. Checking off or deleting a timed todo cancels its scheduled notification and updates Live surface',
      (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    late int firstId;
    late int secondId;
    await tester.runAsync(() async {
      final repo = NoteRepository(db);
      await repo.initialize();
      await repo.updateProfileShowCheckboxes(1, true);
      final t1 = await repo.addTodoItem(1, 'Call Hamza');
      final t2 = await repo.addTodoItem(1, 'Pay rent');
      firstId = t1.id;
      secondId = t2.id;
      await repo.setTodoScheduledTime(firstId, hour: 17, minute: 0);
      await repo.setTodoScheduledTime(secondId, hour: 19, minute: 30);
    });

    await tester.pumpWidget(buildApp(db));
    await tester.pumpAndSettle();

    // Activate Go Live so both todos are armed and live summary is visible.
    await tester.tap(find.byKey(const ValueKey('go_live_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(todoScheduler.scheduledTodos.keys, containsAll([firstId, secondId]));

    // Check off first todo -> cancels its scheduled notification and updates live text.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_$firstId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(todoScheduler.scheduledTodos.containsKey(firstId), isFalse);
    expect(todoScheduler.scheduledTodos.containsKey(secondId), isTrue);
    expect(todoScheduler.cancelledTodoIds, contains(firstId));
    expect(
      lockService.currentLiveNote?.content,
      '• Pay rent — 7:30 PM\n✓ Call Hamza — 5:00 PM',
    );

    // Unchecking first todo re-arms its scheduled notification cleanly.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_$firstId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(todoScheduler.scheduledTodos.containsKey(firstId), isTrue);

    // Check off and delete second todo -> permanently deletes and cancels its schedule.
    await tester.tap(find.byKey(ValueKey('todo_checkbox_$secondId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(ValueKey('todo_delete_$secondId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(todoScheduler.scheduledTodos.containsKey(secondId), isFalse);
    expect(todoScheduler.cancelledTodoIds, contains(secondId));
    expect(lockService.currentLiveNote?.content, '• Call Hamza — 5:00 PM');

    await disposeApp(tester, db);
  });

  test(
      'MethodChannelTodoSchedulerBridge serializes schedule/cancel payloads and routes Mark Done callback',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.alldotstudios.odot/todo_scheduler_test');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'consumePendingMarkDoneTodoIds') {
        return <int>[7];
      }
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final bridge = MethodChannelTodoSchedulerBridge(channel: channel);
    addTearDown(bridge.dispose);

    await bridge.scheduleTodoNotification(
      todoId: 42,
      profileName: 'Work',
      todoTitle: 'Deploy release',
      hour: 8,
      minute: 30,
      formattedTime: '8:30 AM',
    );
    await bridge.cancelTodoNotification(42);
    final pending = await bridge.consumePendingMarkDoneTodoIds();

    expect(calls.first.method, 'scheduleTodo');
    expect(calls.first.arguments['identifier'], 'odot.todo.schedule.42');
    expect(calls.first.arguments['androidNotificationId'], 42.hashCode);
    expect(calls.first.arguments['formattedTime'], '8:30 AM');
    expect(calls[1].method, 'cancelTodo');
    expect(pending, [7]);

    int? markedTodoId;
    bridge.setMarkDoneListener((id) => markedTodoId = id);
    const codec = StandardMethodCodec();
    final resp = await TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(
        const MethodCall('markTodoDoneFromNotification', {'todoId': 42}),
      ),
      (_) {},
    );
    expect(codec.decodeEnvelope(resp!), isTrue);
    expect(markedTodoId, 42);
  });
}
