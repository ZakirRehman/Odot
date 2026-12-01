import 'package:odot/core/capabilities/device_capabilities.dart';
import 'package:odot/domain/models/note_model.dart';

/// Platform abstraction for Lock Screen `● Live` persistence.
///
/// Phase 5 will wire native iOS 16.1+ `ActivityKit`, iOS 15 `UNNotificationRequest`,
/// and Android 7.0+ `ForegroundService` channels behind this interface.
abstract interface class LockScreenService {
  Future<void> startOrUpdateLive(NoteModel note);
  Future<void> endLive();
}

/// Phase 1–2 safe in-process implementation used until native Phase 5 bridges
/// are added. Tracks the active live payload in memory without throwing on
/// desktop/test/emulator runs.
class StubLockScreenService implements LockScreenService {
  StubLockScreenService({required this.capabilities});

  final DeviceCapabilities capabilities;

  NoteModel? currentLiveNote;

  @override
  Future<void> startOrUpdateLive(NoteModel note) async {
    currentLiveNote = note;
  }

  @override
  Future<void> endLive() async {
    currentLiveNote = null;
  }
}
