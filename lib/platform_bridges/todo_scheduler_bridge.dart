import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef TodoNotificationActionListener = void Function(int todoId);

/// Immutable record of a scheduled OS notification for a timed todo item.
@immutable
class ScheduledTodoNotification {
  const ScheduledTodoNotification({
    required this.todoId,
    required this.iosIdentifier,
    required this.androidNotificationId,
    required this.profileName,
    required this.todoTitle,
    required this.hour,
    required this.minute,
    required this.formattedTime,
  });

  final int todoId;
  final String iosIdentifier;
  final int androidNotificationId;
  final String profileName;
  final String todoTitle;
  final int hour;
  final int minute;
  final String formattedTime;
}

/// Platform abstraction for per-todo scheduled alarm notifications across
/// iOS (`UNUserNotificationCenter`) and Android (`AlarmManager`).
abstract interface class TodoSchedulerBridge {
  static String iosIdentifierForTodo(int todoId) =>
      'odot.todo.schedule.$todoId';

  static int androidNotificationIdForTodo(int todoId) => todoId.hashCode;

  Future<void> scheduleTodoNotification({
    required int todoId,
    required String profileName,
    required String todoTitle,
    required int hour,
    required int minute,
    required String formattedTime,
  });

  Future<void> cancelTodoNotification(int todoId);

  Future<void> cancelTodoNotifications(Iterable<int> todoIds);

  Future<List<int>> consumePendingMarkDoneTodoIds();

  void setMarkDoneListener(TodoNotificationActionListener? listener);

  void dispose();
}

/// Production `MethodChannel('com.alldotstudios.odot/todo_scheduler')` bridge.
class MethodChannelTodoSchedulerBridge implements TodoSchedulerBridge {
  MethodChannelTodoSchedulerBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.alldotstudios.odot/todo_scheduler';

  final MethodChannel _channel;
  TodoNotificationActionListener? _markDoneListener;
  bool _handlerRegistered = false;

  @override
  void setMarkDoneListener(TodoNotificationActionListener? listener) {
    _markDoneListener = listener;
    if (!_handlerRegistered) {
      _handlerRegistered = true;
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'markTodoDoneFromNotification') {
      final listener = _markDoneListener;
      if (listener == null) return false;
      final args = call.arguments;
      final todoId = args is Map ? args['todoId'] : null;
      if (todoId is int) {
        listener(todoId);
        return true;
      }
      return false;
    }
    return null;
  }

  @override
  Future<void> scheduleTodoNotification({
    required int todoId,
    required String profileName,
    required String todoTitle,
    required int hour,
    required int minute,
    required String formattedTime,
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>(
        'scheduleTodo',
        <String, dynamic>{
          'todoId': todoId,
          'identifier': TodoSchedulerBridge.iosIdentifierForTodo(todoId),
          'androidNotificationId':
              TodoSchedulerBridge.androidNotificationIdForTodo(todoId),
          'profileName': profileName,
          'todoTitle': todoTitle,
          'hour': hour,
          'minute': minute,
          'formattedTime': formattedTime,
        },
      );
    } on MissingPluginException {
      // Safe no-op on desktop/unsupported targets.
    } on PlatformException {
      // Never crash todo mutations if OS alarm scheduling fails.
    }
  }

  @override
  Future<void> cancelTodoNotification(int todoId) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>(
        'cancelTodo',
        <String, dynamic>{
          'todoId': todoId,
          'identifier': TodoSchedulerBridge.iosIdentifierForTodo(todoId),
          'androidNotificationId':
              TodoSchedulerBridge.androidNotificationIdForTodo(todoId),
        },
      );
    } on MissingPluginException {
      // Safe no-op on desktop/unsupported targets.
    } on PlatformException {
      // Ignore cleanup errors.
    }
  }

  @override
  Future<void> cancelTodoNotifications(Iterable<int> todoIds) async {
    if (kIsWeb) return;
    final ids = todoIds.toList(growable: false);
    if (ids.isEmpty) return;
    try {
      await _channel.invokeMethod<void>(
        'cancelTodos',
        <String, dynamic>{
          'todoIds': ids,
          'identifiers': ids
              .map(TodoSchedulerBridge.iosIdentifierForTodo)
              .toList(growable: false),
          'androidNotificationIds': ids
              .map(TodoSchedulerBridge.androidNotificationIdForTodo)
              .toList(growable: false),
        },
      );
    } on MissingPluginException {
      // Safe no-op on desktop/unsupported targets.
    } on PlatformException {
      // Ignore cleanup errors.
    }
  }

  @override
  Future<List<int>> consumePendingMarkDoneTodoIds() async {
    if (kIsWeb) return const [];
    try {
      final result = await _channel.invokeListMethod<int>(
        'consumePendingMarkDoneTodoIds',
      );
      return result ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  @override
  void dispose() {
    _markDoneListener = null;
    if (_handlerRegistered) {
      _channel.setMethodCallHandler(null);
      _handlerRegistered = false;
    }
  }
}

/// Deterministic in-memory stub implementation for unit and widget tests.
class StubTodoSchedulerBridge implements TodoSchedulerBridge {
  final Map<int, ScheduledTodoNotification> scheduledTodos = {};
  final List<int> cancelledTodoIds = [];
  final List<int> pendingMarkDoneTodoIds = [];
  TodoNotificationActionListener? _listener;

  @override
  Future<void> scheduleTodoNotification({
    required int todoId,
    required String profileName,
    required String todoTitle,
    required int hour,
    required int minute,
    required String formattedTime,
  }) async {
    scheduledTodos[todoId] = ScheduledTodoNotification(
      todoId: todoId,
      iosIdentifier: TodoSchedulerBridge.iosIdentifierForTodo(todoId),
      androidNotificationId:
          TodoSchedulerBridge.androidNotificationIdForTodo(todoId),
      profileName: profileName,
      todoTitle: todoTitle,
      hour: hour,
      minute: minute,
      formattedTime: formattedTime,
    );
  }

  @override
  Future<void> cancelTodoNotification(int todoId) async {
    scheduledTodos.remove(todoId);
    cancelledTodoIds.add(todoId);
  }

  @override
  Future<void> cancelTodoNotifications(Iterable<int> todoIds) async {
    for (final id in todoIds) {
      scheduledTodos.remove(id);
      cancelledTodoIds.add(id);
    }
  }

  @override
  Future<List<int>> consumePendingMarkDoneTodoIds() async {
    final ids = List<int>.from(pendingMarkDoneTodoIds);
    pendingMarkDoneTodoIds.clear();
    return ids;
  }

  @override
  void setMarkDoneListener(TodoNotificationActionListener? listener) {
    _listener = listener;
  }

  void simulateMarkDone(int todoId) {
    _listener?.call(todoId);
  }

  @override
  void dispose() {
    _listener = null;
  }
}
