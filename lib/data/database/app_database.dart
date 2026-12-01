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

@DriftDatabase(tables: [Profiles, Notes, AppPreferences])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(db_conn.openConnection());

  /// Constructor for isolated in-memory unit/widget testing.
  AppDatabase.forTesting(QueryExecutor executor)
      : super(DatabaseConnection(executor, closeStreamsSynchronously: true));

  @override
  int get schemaVersion => 4;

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
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _seedDefaults();
        },
      );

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
