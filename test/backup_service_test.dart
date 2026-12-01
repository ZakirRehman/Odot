import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odot/core/theme/odot_theme_ext.dart';
import 'package:odot/data/database/app_database.dart';
import 'package:odot/data/repositories/note_repository.dart';
import 'package:odot/domain/backup/odot_backup_service.dart';
import 'package:odot/domain/models/note_model.dart';

void main() {
  late AppDatabase db;
  late NoteRepository repo;
  late OdotBackupService backupService;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = NoteRepository(db);
    await repo.initialize();
    backupService = OdotBackupService(repo);
  });

  tearDown(() async {
    await db.close();
  });

  test('buildFileName formats canonical timestamped .odot name', () {
    final name = OdotBackupService.buildFileName(DateTime(2026, 3, 14, 9, 5));
    expect(name, 'odot_backup_20260314_0905.odot');
  });

  test('exportJson and restoreFromJson round-trip profiles, notes, and prefs',
      () async {
    await repo.upsertActiveNote(1, 'Buy espresso beans');
    await repo.archiveActiveNote(1);
    await repo.upsertActiveNote(1, 'Ship release build');
    await repo.setActiveLive(1, true);

    final work = await repo.createProfile(
      'Work',
      themePreset: OdotThemePreset.studioFrost,
    );
    await repo.upsertActiveNote(work.id, 'Review Q3 notes');
    await repo.setActiveProfile(work.id);
    await repo.updateFontStyle(OdotFontStyle.mono);
    await repo.updateAutoGoLiveOnVoice(true);
    await repo.updateHasCompletedOnboarding(true);
    await repo.updateHapticsEnabled(false);

    final exportedJson =
        await backupService.exportJson(now: DateTime.utc(2026, 3, 14, 10, 0));
    final decoded = jsonDecode(exportedJson) as Map<String, dynamic>;
    expect(decoded['format'], OdotBackupService.formatId);
    expect(decoded['schemaVersion'], OdotBackupService.currentSchemaVersion);

    // Restore into a completely fresh in-memory database.
    final freshDb = AppDatabase.forTesting(NativeDatabase.memory());
    final freshRepo = NoteRepository(freshDb);
    await freshRepo.initialize();
    final freshBackup = OdotBackupService(freshRepo);

    final preview = await freshBackup.restoreFromJson(exportedJson);
    expect(preview.profiles.length, 2);
    expect(preview.notes.length, 3);

    final restoredSnapshot = await freshRepo.exportSnapshot();
    expect(restoredSnapshot.preferences.activeProfileId, work.id);
    expect(restoredSnapshot.preferences.fontStyle, OdotFontStyle.mono);
    expect(restoredSnapshot.preferences.autoGoLiveOnVoice, isTrue);
    expect(restoredSnapshot.preferences.hasCompletedOnboarding, isTrue);
    expect(restoredSnapshot.preferences.hapticsEnabled, isFalse);

    final personalActive = await freshRepo.getActiveNote(1);
    expect(personalActive?.content, 'Ship release build');
    expect(personalActive?.isLive, isTrue);

    final workActive = await freshRepo.getActiveNote(work.id);
    expect(workActive?.content, 'Review Q3 notes');

    await freshDb.close();
  });

  test('parseAndValidate rejects invalid format or unsupported schemaVersion',
      () async {
    expect(
      () => backupService.parseAndValidate('not-json'),
      throwsA(isA<FormatException>()),
    );

    expect(
      () => backupService.parseAndValidate(
        jsonEncode({
          'format': 'wrong.format',
          'schemaVersion': 1,
          'profiles': [],
          'notes': [],
        }),
      ),
      throwsA(isA<FormatException>()),
    );

    expect(
      () => backupService.parseAndValidate(
        jsonEncode({
          'format': OdotBackupService.formatId,
          'schemaVersion': 99,
          'profiles': [
            {'id': 1, 'name': 'Personal', 'themeId': 'studio_obsidian'},
          ],
          'notes': [],
        }),
      ),
      throwsA(isA<FormatException>()),
    );

    expect(
      () => backupService.parseAndValidate(
        jsonEncode({
          'format': OdotBackupService.formatId,
          'schemaVersion': 1,
          'profiles': <dynamic>[],
          'notes': <dynamic>[],
        }),
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('restoreFromJson demotes duplicate active notes in same profile safely',
      () async {
    final corruptedDuplicateActiveJson = jsonEncode({
      'format': OdotBackupService.formatId,
      'schemaVersion': 1,
      'exportedAt': DateTime.utc(2026, 3, 14).toIso8601String(),
      'preferences': {
        'activeProfileId': 1,
        'fontStyle': 'sans',
        'hasCompletedOnboarding': true,
        'hapticsEnabled': true,
      },
      'profiles': [
        {
          'id': 1,
          'name': 'Personal',
          'themeId': 'studio_obsidian',
          'createdAt': DateTime.utc(2026, 3, 1).toIso8601String(),
        },
      ],
      'notes': [
        {
          'id': 10,
          'profileId': 1,
          'content': 'First active',
          'status': 'active',
          'isLive': true,
          'createdAt': DateTime.utc(2026, 3, 10).toIso8601String(),
          'updatedAt': DateTime.utc(2026, 3, 10).toIso8601String(),
        },
        {
          'id': 11,
          'profileId': 1,
          'content': 'Second active',
          'status': 'active',
          'isLive': false,
          'createdAt': DateTime.utc(2026, 3, 11).toIso8601String(),
          'updatedAt': DateTime.utc(2026, 3, 11).toIso8601String(),
        },
      ],
    });

    await backupService.restoreFromJson(corruptedDuplicateActiveJson);
    final active = await repo.getActiveNote(1);
    final history = await repo.watchHistoryNotes(1).first;
    expect(active?.content, 'First active');
    expect(history.length, 1);
    expect(history.first.status, NoteStatus.archived);
    expect(history.first.isLive, isFalse);
  });
}
