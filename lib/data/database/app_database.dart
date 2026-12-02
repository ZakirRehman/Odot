import 'package:drift/drift.dart';
import 'package:odot/data/database/db_connection_stub.dart'
    if (dart.library.io) 'package:odot/data/database/db_connection_io.dart'
    as db_conn;

part 'app_database.g.dart';

/// Profiles table — each profile owns at most one active note and its own glass theme.
class Profiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 32)();
  TextColumn get themeId =>
      text().withDefault(const Constant('studio_obsidian'))();
  BoolColumn get showCheckboxes =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
}

/// Notes table — stores active, archived, and 7-day soft-deleted notes.
class Notes extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  TextColumn get content => text()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  BoolColumn get isLive => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt =>
      dateTime().withDefault(currentDateAndTime)();
}

/// Structured todo items for each profile's active card.
class TodoItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get noteId =>
      integer().nullable().references(Notes, #id, onDelete: KeyAction.cascade)();
  TextColumn get content => text()();
  BoolColumn get isCompleted =>
      boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get scheduledHour => integer().nullable()();
  IntColumn get scheduledMinute => integer().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt =>
      dateTime().withDefault(currentDateAndTime)();
}

/// Singleton local preferences row (id = 1).
class AppPreferences extends Table {
  IntColumn get id => integer()();
  IntColumn get activeProfileId => integer().withDefault(const Constant(1))();
  TextColumn get fontStyle => text().withDefault(const Constant('sans'))();
  TextColumn get wallpaperPath => text().nullable()();
  BoolColumn get quickStartKeyboard =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get autoGoLiveOnVoice =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get hasCompletedOnboarding =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get hasSeenSplash =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get hapticsEnabled =>
      boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(tables: [Profiles, Notes, AppPreferences, TodoItems])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(db_conn.openConnection());

  /// Constructor for isolated in-memory unit/widget testing.
  AppDatabase.forTesting(QueryExecutor executor)
      : super(DatabaseConnection(executor, closeStreamsSynchronously: true));

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await _seedDefaults();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.addColumn(appPreferences, appPreferences.autoGoLiveOnVoice);
          }
          if (from < 3) {
            await m.addColumn(
              appPreferences,
              appPreferences.hasCompletedOnboarding,
            );
            await m.addColumn(appPreferences, appPreferences.hapticsEnabled);
          }
          if (from < 4) {
            await m.addColumn(appPreferences, appPreferences.hasSeenSplash);
          }
          if (from < 5) {
            await m.addColumn(profiles, profiles.showCheckboxes);
            await m.createTable(todoItems);
            await _migrateActiveNotesToTodoItems();
          }
          if (from >= 5 && from < 6) {
            await m.addColumn(todoItems, todoItems.scheduledHour);
            await m.addColumn(todoItems, todoItems.scheduledMinute);
          }
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _seedDefaults();
        },
      );

  Future<void> _migrateActiveNotesToTodoItems() async {
    final activeNotes = await (select(notes)
          ..where((tbl) => tbl.status.equals('active')))
        .get();
    for (final note in activeNotes) {
      final lines = note.content
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(growable: false);
      for (var i = 0; i < lines.length; i++) {
        await into(todoItems).insert(
          TodoItemsCompanion.insert(
            profileId: note.profileId,
            noteId: Value(note.id),
            content: lines[i],
            isCompleted: const Value(false),
            sortOrder: Value(i),
            createdAt: Value(note.createdAt),
            updatedAt: Value(note.updatedAt),
          ),
        );
      }
    }
  }

  Future<void> _seedDefaults() async {
    final existingProfiles = await select(profiles).get();
    int defaultProfileId;
    if (existingProfiles.isEmpty) {
      defaultProfileId = await into(profiles).insert(
        ProfilesCompanion.insert(
          name: 'Personal',
          themeId: const Value('studio_obsidian'),
        ),
      );
    } else {
      defaultProfileId = existingProfiles.first.id;
    }

    final existingPrefs = await (select(appPreferences)
          ..where((tbl) => tbl.id.equals(1)))
        .getSingleOrNull();
    if (existingPrefs == null) {
      await into(appPreferences).insert(
        AppPreferencesCompanion.insert(
          id: const Value(1),
          activeProfileId: Value(defaultProfileId),
          fontStyle: const Value('sans'),
        ),
      );
    }
  }
}
