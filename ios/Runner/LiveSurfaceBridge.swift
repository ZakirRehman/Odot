import Flutter
import Foundation
import UIKit
import UserNotifications
import WidgetKit

#if canImport(ActivityKit)
import ActivityKit
#endif

/// Dual-tier iOS Lock Screen & Notification Center bridge (`com.alldotstudios.odot/live_surface`).
///
/// - **Tier A (iOS 16.1+)**: `ActivityKit` Live Activity + Dynamic Island inside `OdotWidgets`.
/// - **Tier B (iOS 15.0+ & Sideloadly fallback)**: Persistent, silent, time-sensitive
///   `UNNotificationRequest` rendered by `OdotLiveNotificationExtension` (`ODOT_LIVE_NOTE`).
final class LiveSurfaceBridge: NSObject, UNUserNotificationCenterDelegate {
  static let channelName = "com.alldotstudios.odot/live_surface"
  static let notificationIdentifier = "odot.live.active.note"
  static let categoryIdentifier = "ODOT_LIVE_NOTE"
  static let actionEditNote = "ODOT_EDIT_NOTE"
  static let actionVoiceUpdate = "ODOT_VOICE_UPDATE"
  static let actionStopLive = "ODOT_STOP_LIVE"
  private static let pendingStopLiveKey = "odot_pending_stop_live_from_notification"

  private weak var channel: FlutterMethodChannel?

  func attach(to binaryMessenger: FlutterBinaryMessenger) {
    let methodChannel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: binaryMessenger
    )
    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = methodChannel

    let center = UNUserNotificationCenter.current()
    center.delegate = self
    registerNotificationCategory(center: center)
  }

  private func registerNotificationCategory(center: UNUserNotificationCenter) {
    let editAction = UNNotificationAction(
      identifier: Self.actionEditNote,
      title: "Edit Note",
      options: [.foreground]
    )
    let voiceAction = UNNotificationAction(
      identifier: Self.actionVoiceUpdate,
      title: "Voice Update",
      options: [.foreground]
    )
    let stopAction = UNNotificationAction(
      identifier: Self.actionStopLive,
      title: "Stop Live",
      options: [.destructive]
    )

    let category = UNNotificationCategory(
      identifier: Self.categoryIdentifier,
      actions: [editAction, voiceAction, stopAction],
      intentIdentifiers: [],
      options: []
    )
    center.setNotificationCategories([category])
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startOrUpdateLive":
      guard let args = call.arguments as? [String: Any] else {
        result(["status": "unavailable", "message": "Invalid arguments."])
        return
      }
      let noteText = (args["noteText"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let profileName = (args["profileName"] as? String) ?? "Personal"
      let themeId = (args["themeId"] as? String) ?? "studio_obsidian"
      let updatedAt = (args["updatedAt"] as? String) ?? ISO8601DateFormatter().string(from: Date())
      let requestPermission = (args["requestPermission"] as? Bool) ?? false

      if noteText.isEmpty {
        endAllLiveSurfaces()
        result(["status": "unavailable"])
        return
      }

      OdotSharedNotePayload.save(
        noteText: noteText,
        profileName: profileName,
        isLive: true,
        themeId: themeId,
        updatedAtIso: updatedAt
      )
      reloadWidgets()

      startOrUpdateLive(
        noteText: noteText,
        profileName: profileName,
        themeId: themeId,
        updatedAt: updatedAt,
        requestPermission: requestPermission,
        completion: result
      )

    case "endLive":
      endAllLiveSurfaces()
      result(nil)

    case "openNotificationSettings":
      DispatchQueue.main.async {
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
      }
      result(nil)

    case "consumePendingStopLive":
      let pending = UserDefaults.standard.bool(forKey: Self.pendingStopLiveKey)
      if pending {
        UserDefaults.standard.removeObject(forKey: Self.pendingStopLiveKey)
      }
      result(pending)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startOrUpdateLive(
    noteText: String,
    profileName: String,
    themeId: String,
    updatedAt: String,
    requestPermission: Bool,
    completion: @escaping FlutterResult
  ) {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      if tryStartOrUpdateActivityKit(
        noteText: noteText,
        profileName: profileName,
        themeId: themeId,
        updatedAt: updatedAt
      ) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(
          withIdentifiers: [Self.notificationIdentifier]
        )
        UNUserNotificationCenter.current().removePendingNotificationRequests(
          withIdentifiers: [Self.notificationIdentifier]
        )
        completion(["status": "activityKit"])
        return
      }
    }
    #endif

    // Tier B: Sideload-safe persistent glass notification fallback (iOS 15.0+ or
    // when ActivityKit is unavailable / missing signing entitlements).
    postFallbackNotification(
      noteText: noteText,
      profileName: profileName,
      themeId: themeId,
      updatedAt: updatedAt,
      requestPermission: requestPermission,
      completion: completion
    )
  }

  #if canImport(ActivityKit)
  @available(iOS 16.1, *)
  private func tryStartOrUpdateActivityKit(
    noteText: String,
    profileName: String,
    themeId: String,
    updatedAt: String
  ) -> Bool {
    let authInfo = ActivityAuthorizationInfo()
    guard authInfo.areActivitiesEnabled else {
      return false
    }

    let state = OdotNoteAttributes.ContentState(
      noteText: noteText,
      updatedAt: updatedAt
    )

    let existing = Activity<OdotNoteAttributes>.activities
    let activeMatches = existing.filter { activity in
      if activity.activityState == .active {
        return true
      }
      if #available(iOS 16.2, *) {
        return activity.activityState == .stale
      }
      return false
    }
    if let current = activeMatches.first(where: {
      $0.attributes.profileName == profileName && $0.attributes.themeId == themeId
    }) {
      Task {
        if #available(iOS 16.2, *) {
          await current.update(ActivityContent(state: state, staleDate: nil))
        } else {
          await current.update(using: state)
        }
      }
      return true
    }

    // End stale activities from a previous profile/theme before starting the new one.
    for activity in activeMatches {
      Task {
        if #available(iOS 16.2, *) {
          await activity.end(nil, dismissalPolicy: .immediate)
        } else {
          await activity.end(dismissalPolicy: .immediate)
        }
      }
    }

    let attributes = OdotNoteAttributes(profileName: profileName, themeId: themeId)
    do {
      if #available(iOS 16.2, *) {
        _ = try Activity.request(
          attributes: attributes,
          content: ActivityContent(state: state, staleDate: nil),
          pushType: nil
        )
      } else {
        _ = try Activity.request(
          attributes: attributes,
          contentState: state,
          pushType: nil
        )
      }
      return true
    } catch {
      // Sideloadly / free Apple ID entitlement errors fall back cleanly to Tier B.
      return false
    }
  }
  #endif

  private func postFallbackNotification(
    noteText: String,
    profileName: String,
    themeId: String,
    updatedAt: String,
    requestPermission: Bool,
    completion: @escaping FlutterResult
  ) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { [weak self] settings in
      guard let self else {
        completion(["status": "unavailable"])
        return
      }

      switch settings.authorizationStatus {
      case .authorized, .provisional, .ephemeral:
        self.scheduleGlassNotification(
          center: center,
          noteText: noteText,
          profileName: profileName,
          themeId: themeId,
          updatedAt: updatedAt,
          completion: completion
        )
      case .notDetermined:
        guard requestPermission else {
          completion(["status": "permissionDenied"])
          return
        }
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
          if granted {
            self.scheduleGlassNotification(
              center: center,
              noteText: noteText,
              profileName: profileName,
              themeId: themeId,
              updatedAt: updatedAt,
              completion: completion
            )
          } else {
            completion([
              "status": "permissionDenied",
              "message": "Enable notifications in Settings to pin Live notes to your Lock Screen."
            ])
          }
        }
      case .denied:
        completion([
          "status": "permissionDenied",
          "message": "Notifications are disabled. Enable them in Settings to pin Live notes."
        ])
      @unknown default:
        completion(["status": "unavailable"])
      }
    }
  }

  private func scheduleGlassNotification(
    center: UNUserNotificationCenter,
    noteText: String,
    profileName: String,
    themeId: String,
    updatedAt: String,
    completion: @escaping FlutterResult
  ) {
    let content = UNMutableNotificationContent()
    content.title = profileName
    content.subtitle = "● LIVE"
    content.body = noteText
    content.sound = nil
    content.categoryIdentifier = Self.categoryIdentifier
    content.threadIdentifier = "odot.live.thread"
    content.userInfo = [
      "noteText": noteText,
      "profileName": profileName,
      "themeId": themeId,
      "updatedAt": updatedAt
    ]
    if #available(iOS 15.0, *) {
      content.interruptionLevel = .timeSensitive
      content.relevanceScore = 1.0
    }

    let request = UNNotificationRequest(
      identifier: Self.notificationIdentifier,
      content: content,
      trigger: nil
    )

    center.add(request) { error in
      if let error {
        completion(["status": "unavailable", "message": error.localizedDescription])
      } else {
        completion(["status": "notificationFallback"])
      }
    }
  }

  private func endAllLiveSurfaces() {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      for activity in Activity<OdotNoteAttributes>.activities {
        Task {
          if #available(iOS 16.2, *) {
            await activity.end(nil, dismissalPolicy: .immediate)
          } else {
            await activity.end(dismissalPolicy: .immediate)
          }
        }
      }
    }
    #endif

    let center = UNUserNotificationCenter.current()
    center.removeDeliveredNotifications(withIdentifiers: [Self.notificationIdentifier])
    center.removePendingNotificationRequests(withIdentifiers: [Self.notificationIdentifier])

    let existing = OdotSharedNotePayload.load()
    OdotSharedNotePayload.save(
      noteText: existing.noteText,
      profileName: existing.profileName,
      isLive: false,
      themeId: existing.themeId,
      updatedAtIso: existing.updatedAtIso
    )
    reloadWidgets()
  }

  private func reloadWidgets() {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
  }

  // MARK: - UNUserNotificationCenterDelegate

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list])
    } else {
      completionHandler([.alert])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    switch response.actionIdentifier {
    case Self.actionVoiceUpdate:
      OdotVoicePendingStore.markLaunchVoiceOrb()
    case Self.actionStopLive:
      endAllLiveSurfaces()
      UserDefaults.standard.set(true, forKey: Self.pendingStopLiveKey)
      DispatchQueue.main.async { [weak self] in
        self?.channel?.invokeMethod("stopLiveFromNotification", arguments: nil) { ack in
          if (ack as? Bool) == true {
            UserDefaults.standard.removeObject(forKey: Self.pendingStopLiveKey)
          }
        }
      }
    case Self.actionEditNote, UNNotificationDefaultActionIdentifier:
      break
    default:
      break
    }
    completionHandler()
  }
}
