import 'package:flutter/foundation.dart';

/// Lifecycle states of a persisted note inside Drift/SQLite.
enum NoteStatus {
  active('active'),
  archived('archived'),
  deleted('deleted');

  const NoteStatus(this.value);

  final String value;

  static NoteStatus fromValue(String value) {
    return NoteStatus.values.firstWhere(
      (s) => s.value == value,
      orElse: () => NoteStatus.active,
    );
  }
}

/// Domain entity representing a single note card or archived entry.
@immutable
class NoteModel {
  const NoteModel({
    required this.id,
    required this.profileId,
    required this.content,
    required this.status,
    required this.isLive,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int profileId;
  final String content;
  final NoteStatus status;
  final bool isLive;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasText => content.trim().isNotEmpty;

  NoteModel copyWith({
    int? id,
    int? profileId,
    String? content,
    NoteStatus? status,
    bool? isLive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return NoteModel(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      content: content ?? this.content,
      status: status ?? this.status,
      isLive: isLive ?? this.isLive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Domain entity representing an individual todo row on a profile's active card.
@immutable
class TodoItemModel {
  const TodoItemModel({
    required this.id,
    required this.profileId,
    this.noteId,
    required this.content,
    this.isCompleted = false,
    this.sortOrder = 0,
    this.scheduledHour,
    this.scheduledMinute,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int profileId;
  final int? noteId;
  final String content;
  final bool isCompleted;
  final int sortOrder;
  final int? scheduledHour;
  final int? scheduledMinute;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasScheduledTime =>
      scheduledHour != null && scheduledMinute != null;

  String? get formattedScheduledTime {
    final hour = scheduledHour;
    final minute = scheduledMinute;
    if (hour == null || minute == null) return null;
    return formatTime12Hour(hour, minute);
  }

  /// Formats 24-hour `(hour, minute)` into crisp 12-hour clock text (e.g. `8:30 AM`).
  static String formatTime12Hour(int hour, int minute) {
    final normalizedHour = hour % 24;
    final period = normalizedHour >= 12 ? 'PM' : 'AM';
    final hour12 = normalizedHour % 12 == 0 ? 12 : normalizedHour % 12;
    final minutePadded = minute.toString().padLeft(2, '0');
    return '$hour12:$minutePadded $period';
  }

  TodoItemModel copyWith({
    int? id,
    int? profileId,
    int? noteId,
    bool clearNoteId = false,
    String? content,
    bool? isCompleted,
    int? sortOrder,
    int? scheduledHour,
    int? scheduledMinute,
    bool clearScheduledTime = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TodoItemModel(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      noteId: clearNoteId ? null : (noteId ?? this.noteId),
      content: content ?? this.content,
      isCompleted: isCompleted ?? this.isCompleted,
      sortOrder: sortOrder ?? this.sortOrder,
      scheduledHour:
          clearScheduledTime ? null : (scheduledHour ?? this.scheduledHour),
      scheduledMinute:
          clearScheduledTime ? null : (scheduledMinute ?? this.scheduledMinute),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
