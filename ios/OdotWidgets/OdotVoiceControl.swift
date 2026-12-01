import Foundation
import SwiftUI
import WidgetKit

#if canImport(AppIntents)
import AppIntents
#endif

#if compiler(>=6.0)
@available(iOS 18.0, *)
struct LaunchOdotVoiceControlIntent: AppIntent {
  static let title: LocalizedStringResource = "Launch ODOT Voice"
  static let description = IntentDescription(
    "Open ODOT directly into the Voice Orb note capture overlay."
  )
  static let openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    OdotVoicePendingStore.markLaunchVoiceOrb()
    return .result()
  }
}

@available(iOS 18.0, *)
struct OdotVoiceControl: ControlWidget {
  static let kind: String = "com.alldotstudios.odot.voice-control"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: LaunchOdotVoiceControlIntent()) {
        Label("ODOT Voice", systemImage: "waveform.and.mic")
          .tint(Color(red: 0.541, green: 0.220, blue: 0.851))
      }
    }
    .displayName("ODOT Voice")
    .description("Capture a logical voice note instantly")
  }
}
#endif
