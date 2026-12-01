import Foundation
import AppIntents

@available(iOS 16.0, *)
struct CaptureOdotIntent: AppIntent {
  static let title: LocalizedStringResource = "Add Note in ODOT"
  static let description = IntentDescription(
    "Capture a spoken thought directly into your active ODOT note card."
  )
  static let openAppWhenRun: Bool = true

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
