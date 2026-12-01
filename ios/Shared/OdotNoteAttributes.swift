import Foundation
import SwiftUI

#if canImport(ActivityKit)
import ActivityKit
#endif

/// Shared App Group identifier with automatic fallback to `UserDefaults.standard`
/// for unsigned / free Apple ID Sideloadly installations.
enum OdotAppGroup {
  static let identifier = "group.com.alldotstudios.odot"

  static var sharedDefaults: UserDefaults {
    UserDefaults(suiteName: identifier) ?? .standard
  }
}

/// Active note payload shared between `Runner`, `OdotWidgets`, and
/// `OdotLiveNotificationExtension`.
struct OdotSharedNotePayload {
  let noteText: String
  let profileName: String
  let isLive: Bool
  let themeId: String
  let updatedAtIso: String

  var hasText: Bool {
    !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  static func save(
    noteText: String,
    profileName: String,
    isLive: Bool,
    themeId: String,
    updatedAtIso: String
  ) {
    let stores: [UserDefaults] = {
      if let groupStore = UserDefaults(suiteName: OdotAppGroup.identifier) {
        return [groupStore, .standard]
      }
      return [.standard]
    }()

    for store in stores {
      store.set(noteText, forKey: "noteText")
      store.set(profileName, forKey: "profileName")
      store.set(isLive, forKey: "isLive")
      store.set(themeId, forKey: "themeId")
      store.set(updatedAtIso, forKey: "updatedAt")
    }
  }

  static func load() -> OdotSharedNotePayload {
    let groupStore = UserDefaults(suiteName: OdotAppGroup.identifier)
    let groupText = groupStore?.string(forKey: "noteText")
    let standardText = UserDefaults.standard.string(forKey: "noteText")

    let useGroup = groupText != nil || (groupStore?.string(forKey: "profileName") != nil)
    let source = useGroup ? (groupStore ?? .standard) : .standard

    return OdotSharedNotePayload(
      noteText: source.string(forKey: "noteText") ?? standardText ?? "",
      profileName: source.string(forKey: "profileName") ?? "Personal",
      isLive: source.bool(forKey: "isLive"),
      themeId: source.string(forKey: "themeId") ?? "studio_obsidian",
      updatedAtIso: source.string(forKey: "updatedAt") ?? ""
    )
  }
}

/// Extracted AllDotStudios glass color palette tokens for iOS extensions.
enum OdotExtensionPalette {
  static let obsidianNavy = Color(red: 0.055, green: 0.075, blue: 0.141) // #0E1324
  static let royalPurple = Color(red: 0.353, green: 0.118, blue: 0.659)  // #5A1EA8
  static let electricViolet = Color(red: 0.541, green: 0.220, blue: 0.851) // #8A38D9
  static let orchidMagenta = Color(red: 0.925, green: 0.447, blue: 0.969)  // #EC72F7
  static let studioCrimson = Color(red: 0.882, green: 0.133, blue: 0.133)  // #E12222
  static let pureFrostWhite = Color.white

  static var glassBorderGradient: LinearGradient {
    glassBorderGradient()
  }

  static func glassBorderGradient(opacity: Double = 1.0) -> LinearGradient {
    LinearGradient(
      colors: [
        electricViolet.opacity(opacity),
        orchidMagenta.opacity(opacity),
      ],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
  }
}

#if canImport(ActivityKit)
@available(iOS 16.1, *)
public struct OdotNoteAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    public var noteText: String
    public var updatedAt: String

    public init(noteText: String, updatedAt: String) {
      self.noteText = noteText
      self.updatedAt = updatedAt
    }
  }

  public var profileName: String
  public var themeId: String

  public init(profileName: String, themeId: String) {
    self.profileName = profileName
    self.themeId = themeId
  }
}
#endif
