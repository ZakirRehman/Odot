import Foundation
import AppIntents
import UserNotifications

@available(iOS 16.0, *)
struct AddOdotVoiceTodoIntent: AppIntent {
  static let title: LocalizedStringResource = "Add Todo in ODOT"
  static let description = IntentDescription(
    "Hands-free background Siri capture that saves spoken todos and times to ODOT even while the app is closed."
  )
  static let openAppWhenRun: Bool = false

  @Parameter(
    title: "Task",
    requestValueDialog: IntentDialog("What would you like to add to ODOT?")
  )
  var taskText: String?

  func perform() async throws -> some IntentResult & ProvidesDialog {
    var rawText = taskText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if rawText.isEmpty {
      let spokenTask = try await $taskText.requestValue(
        "What would you like to add to ODOT?"
      )
      rawText = spokenTask.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    guard !rawText.isEmpty else {
      return .result(dialog: "Nothing was added to ODOT.")
    }

    OdotVoicePendingStore.enqueueBackgroundUtterance(rawText)
    await postConfirmationNotification(for: rawText)

    return .result(dialog: "Added to ODOT: \(rawText)")
  }

  private func postConfirmationNotification(for text: String) async {
    let center = UNUserNotificationCenter.current()
    let settings = await center.notificationSettings()
    guard settings.authorizationStatus == .authorized ||
      settings.authorizationStatus == .provisional ||
      settings.authorizationStatus == .ephemeral else {
      return
    }

    let content = UNMutableNotificationContent()
    content.title = "ODOT"
    content.body = "Added to ODOT: \(text)"
    content.sound = .default

    let request = UNNotificationRequest(
      identifier: "odot.siri.confirm.\(UUID().uuidString)",
      content: content,
      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.2, repeats: false)
    )
    try? await center.add(request)
  }
}

@available(iOS 17.0, *)
struct OdotAppShortcuts: AppShortcutsProvider {
  @AppShortcutsBuilder
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AddOdotVoiceTodoIntent(),
      phrases: [
        "Add a todo in \(.applicationName)",
        "Add a note in \(.applicationName)",
        "Capture a voice note in \(.applicationName)",
        "Quick todo in \(.applicationName)"
      ],
      shortTitle: "Add Todo",
      systemImageName: "waveform.circle.fill"
    )
  }
}
