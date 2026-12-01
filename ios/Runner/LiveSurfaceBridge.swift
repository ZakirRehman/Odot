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
/// - **Tier A (iOS 16.1+ with `OdotWidgets.appex` present)**: `ActivityKit` Live Activity + Dynamic Island.
/// - **Tier B (iOS 15.0+ & Sideloadly fallback when `.appex` extensions are stripped)**:
///   Persistent, silent, time-sensitive `UNNotificationRequest` (`odot.live.active.note`)
///   with foreground banner/list presentation and automatic Lock Screen re-posting on
///   `UIApplication.didEnterBackgroundNotification`.
final class LiveSurfaceBridge: NSObject, UNUserNotificationCenterDelegate {
  static let channelName = "com.alldotstudios.odot/live_surface"
  static let notificationIdentifier = "odot.live.active.note"
  static let categoryIdentifier = "ODOT_LIVE_NOTE"
  static let actionEditNote = "ODOT_EDIT_NOTE"
  static let actionVoiceUpdate = "ODOT_VOICE_UPDATE"
  static let actionStopLive = "ODOT_STOP_LIVE"

  private static let widgetExtensionName = "OdotWidgets.appex"
  private static let pendingStopLiveKey = "odot_pending_stop_live_from_notification"
  private static let liveIsActiveKey = "odot_live_surface_is_live"
  private static let liveNoteTextKey = "odot_live_surface_note_text"
  private static let liveProfileNameKey = "odot_live_surface_profile_name"
  private static let liveThemeIdKey = "odot_live_surface_theme_id"
  private static let liveUpdatedAtKey = "odot_live_surface_updated_at"
  private static let liveUsingFallbackKey = "odot_live_surface_using_fallback"

  private weak var channel: FlutterMethodChannel?
  private var backgroundObserver: NSObjectProtocol?

  deinit {
    if let backgroundObserver {
      NotificationCenter.default.removeObserver(backgroundObserver)
    }
  }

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
    if center.delegate == nil {
      center.delegate = self
    }
    Self.registerNotificationCategory(center: center)

    if let existingObserver = backgroundObserver {
      NotificationCenter.default.removeObserver(existingObserver)
    }
    backgroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.repostLiveNotificationOnBackgroundIfNeeded()
    }
  }

  static func isOdotLiveNotification(_ notification: UNNotification) -> Bool {
    let req = notification.request
    return req.identifier == notificationIdentifier ||
      req.content.categoryIdentifier == categoryIdentifier
  }

  static func registerNotificationCategory(
    center: UNUserNotificationCenter = .current()
  ) {
    let editAction = UNNotificationAction(
      identifier: actionEditNote,
      title: "Edit Note",
      options: [.foreground]
    )
    let voiceAction = UNNotificationAction(
      identifier: actionVoiceUpdate,
      title: "Voice Update",
      options: [.foreground]
    )
    let stopAction = UNNotificationAction(
      identifier: actionStopLive,
      title: "Stop Live",
      options: [.destructive]
    )

    let category = UNNotificationCategory(
      identifier: categoryIdentifier,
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
        result([
          "shown": false,
          "mode": "notification_fallback",
          "permission": "authorized",
          "status": "unavailable",
          "message": "Invalid arguments."
        ])
        return
      }
      let noteText = (args["noteText"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let profileName = (args["profileName"] as? String) ?? "Personal"
      let themeId = (args["themeId"] as? String) ?? "studio_obsidian"
      let updatedAt = (args["updatedAt"] as? String) ?? ISO8601DateFormatter().string(from: Date())
      let requestPermission = (args["requestPermission"] as? Bool) ?? false

      if noteText.isEmpty {
        endAllLiveSurfaces()
        result([
          "shown": false,
          "mode": "notification_fallback",
          "permission": "authorized",
          "status": "unavailable"
        ])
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

    case "openNotificationSettings", "openAppSettings":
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

  private func hasWidgetExtensionPlugIn() -> Bool {
    guard let plugInsURL = Bundle.main.builtInPlugInsURL else {
      return false
    }
    let widgetExtensionURL = plugInsURL.appendingPathComponent(Self.widgetExtensionName)
    return FileManager.default.fileExists(atPath: widgetExtensionURL.path)
  }

  private func persistLiveSurfaceState(
    isLive: Bool,
    noteText: String,
    profileName: String,
    themeId: String,
    updatedAt: String,
    usingFallback: Bool
  ) {
    let defaults = UserDefaults.standard
    defaults.set(isLive, forKey: Self.liveIsActiveKey)
    defaults.set(noteText, forKey: Self.liveNoteTextKey)
    defaults.set(profileName, forKey: Self.liveProfileNameKey)
    defaults.set(themeId, forKey: Self.liveThemeIdKey)
    defaults.set(updatedAt, forKey: Self.liveUpdatedAtKey)
    defaults.set(usingFallback, forKey: Self.liveUsingFallbackKey)
  }

  private func clearPersistedLiveSurfaceState() {
    let defaults = UserDefaults.standard
    defaults.set(false, forKey: Self.liveIsActiveKey)
    defaults.set(false, forKey: Self.liveUsingFallbackKey)
    defaults.removeObject(forKey: Self.liveNoteTextKey)
    defaults.removeObject(forKey: Self.liveProfileNameKey)
    defaults.removeObject(forKey: Self.liveThemeIdKey)
    defaults.removeObject(forKey: Self.liveUpdatedAtKey)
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
    if hasWidgetExtensionPlugIn() {
      if #available(iOS 16.1, *) {
        if tryStartOrUpdateActivityKit(
          noteText: noteText,
          profileName: profileName,
          themeId: themeId,
          updatedAt: updatedAt
        ) {
          persistLiveSurfaceState(
            isLive: true,
            noteText: noteText,
            profileName: profileName,
            themeId: themeId,
            updatedAt: updatedAt,
            usingFallback: false
          )
          UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: [Self.notificationIdentifier]
          )
          UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [Self.notificationIdentifier]
          )
          completion([
            "shown": true,
            "mode": "activity_kit",
            "permission": "authorized",
            "status": "activityKit"
          ])
          return
        }
      }
    }
    #endif

    // Tier B: Sideload-safe persistent glass notification fallback (iOS 15.0+,
    // stripped `.appex` extensions, or when ActivityKit is unavailable).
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
    Self.registerNotificationCategory(center: center)
    center.getNotificationSettings { [weak self] settings in
      guard let self else {
        DispatchQueue.main.async {
          completion([
            "shown": false,
            "mode": "notification_fallback",
            "permission": "authorized",
            "status": "unavailable"
          ])
        }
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
          triggerDelaySeconds: nil,
          completion: completion
        )
      case .notDetermined:
        guard requestPermission else {
          self.clearPersistedLiveSurfaceState()
          DispatchQueue.main.async {
            completion([
              "shown": false,
              "mode": "notification_fallback",
              "permission": "denied",
              "status": "permissionDenied",
              "message": "Enable notifications in Settings to pin Live notes to your Lock Screen."
            ])
          }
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
              triggerDelaySeconds: nil,
              completion: completion
            )
          } else {
            self.clearPersistedLiveSurfaceState()
            DispatchQueue.main.async {
              completion([
                "shown": false,
                "mode": "notification_fallback",
                "permission": "denied",
                "status": "permissionDenied",
                "message": "Enable notifications in Settings to pin Live notes to your Lock Screen."
              ])
            }
          }
        }
      case .denied:
        self.clearPersistedLiveSurfaceState()
        DispatchQueue.main.async {
          completion([
            "shown": false,
            "mode": "notification_fallback",
            "permission": "denied",
            "status": "permissionDenied",
            "message": "Notifications are disabled. Enable them in Settings to pin Live notes."
          ])
        }
      @unknown default:
        DispatchQueue.main.async {
          completion([
            "shown": false,
            "mode": "notification_fallback",
            "permission": "authorized",
            "status": "unavailable"
          ])
        }
      }
    }
  }

  private func scheduleGlassNotification(
    center: UNUserNotificationCenter,
    noteText: String,
    profileName: String,
    themeId: String,
    updatedAt: String,
    triggerDelaySeconds: TimeInterval?,
    completion: FlutterResult?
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

    let trigger: UNNotificationTrigger? = triggerDelaySeconds.map {
      UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false)
    }

    let request = UNNotificationRequest(
      identifier: Self.notificationIdentifier,
      content: content,
      trigger: trigger
    )

    center.add(request) { [weak self] error in
      if let error {
        self?.clearPersistedLiveSurfaceState()
        DispatchQueue.main.async {
          completion?([
            "shown": false,
            "mode": "notification_fallback",
            "permission": "authorized",
            "status": "unavailable",
            "message": error.localizedDescription
          ])
        }
      } else {
        self?.persistLiveSurfaceState(
          isLive: true,
          noteText: noteText,
          profileName: profileName,
          themeId: themeId,
          updatedAt: updatedAt,
          usingFallback: true
        )
        DispatchQueue.main.async {
          completion?([
            "shown": true,
            "mode": "notification_fallback",
            "permission": "authorized",
            "status": "notificationFallback"
          ])
        }
      }
    }
  }

  private func repostLiveNotificationOnBackgroundIfNeeded() {
    let defaults = UserDefaults.standard
    guard defaults.bool(forKey: Self.liveIsActiveKey) else {
      return
    }
    let usingFallback = defaults.bool(forKey: Self.liveUsingFallbackKey) || !hasWidgetExtensionPlugIn()
    guard usingFallback else {
      return
    }

    let noteText = (defaults.string(forKey: Self.liveNoteTextKey) ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !noteText.isEmpty else {
      return
    }
    let profileName = defaults.string(forKey: Self.liveProfileNameKey) ?? "Personal"
    let themeId = defaults.string(forKey: Self.liveThemeIdKey) ?? "studio_obsidian"
    let updatedAt = defaults.string(forKey: Self.liveUpdatedAtKey) ?? ISO8601DateFormatter().string(from: Date())

    var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    let endBgTask: () -> Void = {
      DispatchQueue.main.async {
        if bgTaskId != .invalid {
          UIApplication.shared.endBackgroundTask(bgTaskId)
          bgTaskId = .invalid
        }
      }
    }

    bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "odot.repostLiveLockScreen") {
      endBgTask()
    }

    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { [weak self] settings in
      guard let self else {
        endBgTask()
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
          triggerDelaySeconds: 0.4
        ) { _ in
          endBgTask()
        }
      default:
        endBgTask()
      }
    }
  }

  private func endAllLiveSurfaces() {
    clearPersistedLiveSurfaceState()

    #if canImport(ActivityKit)
    if hasWidgetExtensionPlugIn() {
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

  func handleNotificationResponse(
    _ response: UNNotificationResponse,
    completionHandler: @escaping () -> Void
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
    handleNotificationResponse(response, completionHandler: completionHandler)
  }
}
