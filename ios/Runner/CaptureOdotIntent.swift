import Foundation
import AppIntents

/// Thread-safe iOS 15+ handoff store connecting Siri AppIntents and deep-link
/// launches (`odot://voice`) to Flutter's `com.alldotstudios.odot/voice_bridge`
/// MethodChannel without dropping cold-start events.
enum OdotVoicePendingStore {
  private static let transcriptKey = "odot_pending_siri_transcript"
  private static let launchOrbKey = "odot_pending_launch_voice_orb"
  static let siriCapturedNotification = Notification.Name("com.alldotstudios.odot.siriCapturedNote")
  static let launchVoiceOrbNotification = Notification.Name("com.alldotstudios.odot.launchVoiceOrb")

  static func save(_ transcript: String) {
    let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    UserDefaults.standard.set(trimmed, forKey: transcriptKey)
    NotificationCenter.default.post(
      name: siriCapturedNotification,
      object: nil,
      userInfo: ["transcript": trimmed]
    )
  }

  static func markLaunchVoiceOrb() {
    UserDefaults.standard.set(true, forKey: launchOrbKey)
    NotificationCenter.default.post(
      name: launchVoiceOrbNotification,
      object: nil
    )
  }

  static func consumePendingPayload() -> [String: Any]? {
    if let value = UserDefaults.standard.string(forKey: transcriptKey),
       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      UserDefaults.standard.removeObject(forKey: transcriptKey)
      return [
        "type": "siriCapturedNote",
        "transcript": value
      ]
    }
    if UserDefaults.standard.bool(forKey: launchOrbKey) {
      UserDefaults.standard.removeObject(forKey: launchOrbKey)
      return [
        "type": "launchVoiceOrb"
      ]
    }
    return nil
  }

  static func clearTranscript() {
    UserDefaults.standard.removeObject(forKey: transcriptKey)
  }

  static func clearLaunchVoiceOrb() {
    UserDefaults.standard.removeObject(forKey: launchOrbKey)
  }
}

@available(iOS 16.0, *)
struct CaptureOdotIntent: AppIntent {
  static var title: LocalizedStringResource = "Add Note in ODOT"
  static var description = IntentDescription(
    "Capture a spoken thought directly into your active ODOT note card."
  )
  static var openAppWhenRun: Bool = true

  @Parameter(
    title: "Note",
    requestValueDialog: IntentDialog("What's your note?")
  )
  var noteText: String

  @MainActor
  func perform() async throws -> some IntentResult {
    OdotVoicePendingStore.save(noteText)
    return .result()
  }
}

@available(iOS 16.0, *)
struct OdotAppShortcuts: AppShortcutsProvider {
  @AppShortcutsBuilder
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: CaptureOdotIntent(),
      phrases: [
        "Add a note in \(.applicationName)",
        "Set my note in \(.applicationName)",
        "Write a note in \(.applicationName)",
        "Remember in \(.applicationName)"
      ],
      shortTitle: "Add Note",
      systemImageName: "note.text"
    )
  }
}
