import Foundation

/// Thread-safe cross-process handoff store connecting App Intents (`Runner` and
/// `OdotWidgets` ControlWidget) and `odot://voice` deep links to Flutter's
/// `com.alldotstudios.odot/voice_bridge` channel without dropping cold starts.
enum OdotVoicePendingStore {
  private static let transcriptKey = "odot_pending_siri_transcript"
  private static let backgroundQueueKey = "odot_pending_siri_queue"
  private static let launchOrbKey = "odot_pending_launch_voice_orb"
  private static let deepLinkLaunchKey = "odot_pending_deep_link_launch"

  static let darwinLaunchOrbNotificationName = "com.alldotstudios.odot.launchVoiceOrb"
  static let siriCapturedNotification = Notification.Name("com.alldotstudios.odot.siriCapturedNote")
  static let launchVoiceOrbNotification = Notification.Name(darwinLaunchOrbNotificationName)

  private static var stores: [UserDefaults] {
    var list: [UserDefaults] = []
    if let shared = UserDefaults(suiteName: OdotAppGroup.identifier) {
      list.append(shared)
    }
    list.append(.standard)
    return list
  }

  static func save(_ transcript: String) {
    let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    for store in stores {
      store.set(trimmed, forKey: transcriptKey)
    }
    NotificationCenter.default.post(
      name: siriCapturedNotification,
      object: nil,
      userInfo: ["transcript": trimmed]
    )
  }

  static func markLaunchVoiceOrb(postDarwin: Bool = true) {
    for store in stores {
      store.set(true, forKey: launchOrbKey)
    }
    NotificationCenter.default.post(
      name: launchVoiceOrbNotification,
      object: nil
    )
    if postDarwin {
      postDarwinLaunchOrbNotification()
    }
  }

  static func markDeepLinkLaunch() {
    for store in stores {
      store.set(true, forKey: deepLinkLaunchKey)
    }
  }

  static func hasPendingSystemLaunch() -> Bool {
    var launchedViaDeepLink = false
    for store in stores {
      if let value = store.string(forKey: transcriptKey),
         !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return true
      }
      if store.bool(forKey: launchOrbKey) {
        return true
      }
      if store.bool(forKey: deepLinkLaunchKey) {
        launchedViaDeepLink = true
      }
    }
    if launchedViaDeepLink {
      for store in stores {
        store.removeObject(forKey: deepLinkLaunchKey)
      }
      return true
    }
    return false
  }

  static func consumePendingPayload() -> [String: Any]? {
    for store in stores {
      if let value = store.string(forKey: transcriptKey),
         !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        clearTranscript()
        return [
          "type": "siriCapturedNote",
          "transcript": value
        ]
      }
    }
    for store in stores {
      if store.bool(forKey: launchOrbKey) {
        clearLaunchVoiceOrb()
        return [
          "type": "launchVoiceOrb"
        ]
      }
    }
    return nil
  }

  static func clearTranscript() {
    for store in stores {
      store.removeObject(forKey: transcriptKey)
    }
  }

  static func clearLaunchVoiceOrb() {
    for store in stores {
      store.removeObject(forKey: launchOrbKey)
    }
  }

  static func enqueueBackgroundUtterance(_ transcript: String) {
    let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    for store in stores {
      var queue = store.stringArray(forKey: backgroundQueueKey) ?? []
      queue.append(trimmed)
      store.set(queue, forKey: backgroundQueueKey)
      store.synchronize()
    }
    NotificationCenter.default.post(
      name: siriCapturedNotification,
      object: nil,
      userInfo: ["transcript": trimmed]
    )
  }

  static func consumeBackgroundQueue() -> [String] {
    var collected: [String] = []
    for store in stores {
      let items = store.stringArray(forKey: backgroundQueueKey) ?? []
      if !items.isEmpty {
        if collected.isEmpty {
          collected = items
        } else {
          for item in items where !collected.contains(item) {
            collected.append(item)
          }
        }
        store.removeObject(forKey: backgroundQueueKey)
        store.synchronize()
      }
    }
    return collected
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  static func repostPendingNotificationsIfNeeded() {
    for store in stores {
      if let value = store.string(forKey: transcriptKey),
         !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        NotificationCenter.default.post(
          name: siriCapturedNotification,
          object: nil,
          userInfo: ["transcript": value]
        )
        return
      }
    }
    for store in stores {
      if store.bool(forKey: launchOrbKey) {
        NotificationCenter.default.post(
          name: launchVoiceOrbNotification,
          object: nil
        )
        return
      }
    }
  }

  private static func postDarwinLaunchOrbNotification() {
    let center = CFNotificationCenterGetDarwinNotifyCenter()
    let name = CFNotificationName(darwinLaunchOrbNotificationName as CFString)
    CFNotificationCenterPostNotification(center, name, nil, nil, true)
  }
}
