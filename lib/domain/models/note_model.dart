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
