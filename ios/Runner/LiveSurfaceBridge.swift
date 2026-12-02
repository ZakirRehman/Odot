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
  static let todoSchedulerChannelName = "com.alldotstudios.odot/todo_scheduler"
  static let notificationIdentifier = "odot.live.active.note"
  static let todoSchedulePrefix = "odot.todo.schedule."
  static let categoryIdentifier = "ODOT_LIVE_NOTE"
  static let todoCategoryIdentifier = "ODOT_TODO_ALERT"
  static let actionEditNote = "ODOT_EDIT_NOTE"
  static let actionVoiceUpdate = "ODOT_VOICE_UPDATE"
  static let actionStopLive = "ODOT_STOP_LIVE"
  static let actionTodoMarkDone = "ODOT_TODO_MARK_DONE"
  static let actionTodoSnooze10m = "ODOT_TODO_SNOOZE_10M"
  static let actionTodoOpen = "ODOT_TODO_OPEN"

  private static let widgetExtensionName = "OdotWidgets.appex"
  private static let pendingStopLiveKey = "odot_pending_stop_live_from_notification"
  private static let pendingMarkDoneTodoIdsKey = "odot_pending_mark_done_todo_ids"
  private static let liveIsActiveKey = "odot_live_surface_is_live"
  private static let liveNoteTextKey = "odot_live_surface_note_text"
  private static let liveProfileNameKey = "odot_live_surface_profile_name"
  private static let liveThemeIdKey = "odot_live_surface_theme_id"
  private static let liveUpdatedAtKey = "odot_live_surface_updated_at"
  private static let liveUsingFallbackKey = "odot_live_surface_using_fallback"

  private weak var channel: FlutterMethodChannel?
  private weak var todoSchedulerChannel: FlutterMethodChannel?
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

    let schedulerChannel = FlutterMethodChannel(
      name: Self.todoSchedulerChannelName,
      binaryMessenger: binaryMessenger
    )
    schedulerChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleTodoScheduler(call, result: result)
    }
    self.todoSchedulerChannel = schedulerChannel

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

  static func isOdotTodoNotification(_ notification: UNNotification) -> Bool {
    let req = notification.request
    return req.identifier.hasPrefix(todoSchedulePrefix) ||
      req.content.categoryIdentifier == todoCategoryIdentifier
  }

  static func isOdotNotification(_ notification: UNNotification) -> Bool {
    return isOdotLiveNotification(notification) || isOdotTodoNotification(notification)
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

    let liveCategory = UNNotificationCategory(
      identifier: categoryIdentifier,
      actions: [editAction, voiceAction, stopAction],
      intentIdentifiers: [],
      options: []
    )

    let markDoneAction = UNNotificationAction(
      identifier: actionTodoMarkDone,
      title: "Mark Done",
      options: []
    )
    let snoozeAction = UNNotificationAction(
      identifier: actionTodoSnooze10m,
      title: "Snooze 10m",
      options: []
    )
    let openAction = UNNotificationAction(
      identifier: actionTodoOpen,
      title: "Open ODOT",
      options: [.foreground]
    )

    let todoCategory = UNNotificationCategory(
      identifier: todoCategoryIdentifier,
      actions: [markDoneAction, snoozeAction, openAction],
      intentIdentifiers: [],
      options: []
    )

    center.setNotificationCategories([liveCategory, todoCategory])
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

  private func handleTodoScheduler(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    Self.registerNotificationCategory(center: center)

    switch call.method {
    case "scheduleTodo":
      guard let args = call.arguments as? [String: Any],
            let todoId = args["todoId"] as? Int,
            let hour = args["hour"] as? Int,
            let minute = args["minute"] as? Int else {
        result(nil)
        return
      }
      let identifier = (args["identifier"] as? String) ?? "\(Self.todoSchedulePrefix)\(todoId)"
      let profileName = (args["profileName"] as? String) ?? "Personal"
      let todoTitle = (args["todoTitle"] as? String) ?? "Todo"
      let formattedTime = (args["formattedTime"] as? String) ?? ""

      scheduleTodoCalendarNotification(
        center: center,
        todoId: todoId,
        identifier: identifier,
        profileName: profileName,
        todoTitle: todoTitle,
        hour: hour,
        minute: minute,
        formattedTime: formattedTime,
        completion: result
      )

    case "cancelTodo":
      guard let args = call.arguments as? [String: Any] else {
        result(nil)
        return
      }
      let identifier: String
      if let explicit = args["identifier"] as? String {
        identifier = explicit
      } else if let todoId = args["todoId"] as? Int {
        identifier = "\(Self.todoSchedulePrefix)\(todoId)"
      } else {
        result(nil)
        return
      }
      center.removePendingNotificationRequests(withIdentifiers: [identifier])
      center.removeDeliveredNotifications(withIdentifiers: [identifier])
      result(nil)

    case "cancelTodos":
      let args = call.arguments as? [String: Any]
      var identifiers = (args?["identifiers"] as? [String]) ?? []
      if identifiers.isEmpty, let todoIds = args?["todoIds"] as? [Int] {
        identifiers = todoIds.map { "\(Self.todoSchedulePrefix)\($0)" }
      }
      if !identifiers.isEmpty {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
      }
      result(nil)

    case "consumePendingMarkDoneTodoIds":
      let ids = UserDefaults.standard.array(forKey: Self.pendingMarkDoneTodoIdsKey) as? [Int] ?? []
      if !ids.isEmpty {
        UserDefaults.standard.removeObject(forKey: Self.pendingMarkDoneTodoIdsKey)
      }
      result(ids)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func scheduleTodoCalendarNotification(
    center: UNUserNotificationCenter,
    todoId: Int,
    identifier: String,
    profileName: String,
    todoTitle: String,
    hour: Int,
    minute: Int,
    formattedTime: String,
    completion: @escaping FlutterResult
  ) {
    let scheduleBlock: () -> Void = {
      let calendar = Calendar.current
      let now = Date()
      var target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
      if target <= now {
        target = calendar.date(byAdding: .day, value: 1, to: target) ?? target
      }
      let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: target)
      let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)

      let content = UNMutableNotificationContent()
      content.title = "● \(profileName)"
      content.body = formattedTime.isEmpty ? todoTitle : "\(todoTitle) • \(formattedTime)"
      content.sound = .default
      content.categoryIdentifier = Self.todoCategoryIdentifier
      content.threadIdentifier = "odot.todo.alarms"
      content.userInfo = [
        "todoId": todoId,
        "profileName": profileName,
        "todoTitle": todoTitle,
        "formattedTime": formattedTime
      ]
      if #available(iOS 15.0, *) {
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 0.95
      }

      let request = UNNotificationRequest(
        identifier: identifier,
        content: content,
        trigger: trigger
      )
      center.removePendingNotificationRequests(withIdentifiers: [identifier])
      center.add(request) { _ in
        DispatchQueue.main.async {
          completion(nil)
        }
      }
    }

    center.getNotificationSettings { settings in
      switch settings.authorizationStatus {
      case .authorized, .provisional, .ephemeral:
        scheduleBlock()
      case .notDetermined:
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
          if granted {
            scheduleBlock()
          } else {
            DispatchQueue.main.async {
              completion(nil)
            }
          }
        }
      case .denied:
        DispatchQueue.main.async {
          completion(nil)
        }
      @unknown default:
        DispatchQueue.main.async {
          completion(nil)
        }
      }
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
    let request = response.notification.request
    let userInfo = request.content.userInfo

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
    case Self.actionTodoMarkDone:
      if let todoId = userInfo["todoId"] as? Int {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [request.identifier])

        var pending = UserDefaults.standard.array(forKey: Self.pendingMarkDoneTodoIdsKey) as? [Int] ?? []
        if !pending.contains(todoId) {
          pending.append(todoId)
          UserDefaults.standard.set(pending, forKey: Self.pendingMarkDoneTodoIdsKey)
        }
        DispatchQueue.main.async { [weak self] in
          self?.todoSchedulerChannel?.invokeMethod(
            "markTodoDoneFromNotification",
            arguments: ["todoId": todoId]
          ) { ack in
            if (ack as? Bool) == true {
              var current = UserDefaults.standard.array(forKey: Self.pendingMarkDoneTodoIdsKey) as? [Int] ?? []
              current.removeAll { $0 == todoId }
              UserDefaults.standard.set(current, forKey: Self.pendingMarkDoneTodoIdsKey)
            }
          }
        }
      }
    case Self.actionTodoSnooze10m:
      if let todoId = userInfo["todoId"] as? Int {
        let profileName = (userInfo["profileName"] as? String) ?? "Personal"
        let todoTitle = (userInfo["todoTitle"] as? String) ?? "Todo"
        let formattedTime = (userInfo["formattedTime"] as? String) ?? ""
        let content = UNMutableNotificationContent()
        content.title = "● \(profileName)"
        content.body = formattedTime.isEmpty ? todoTitle : "\(todoTitle) • Snoozed 10m"
        content.sound = .default
        content.categoryIdentifier = Self.todoCategoryIdentifier
        content.threadIdentifier = "odot.todo.alarms"
        content.userInfo = userInfo
        if #available(iOS 15.0, *) {
          content.interruptionLevel = .timeSensitive
          content.relevanceScore = 0.95
        }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false)
        let snoozeRequest = UNNotificationRequest(
          identifier: "\(Self.todoSchedulePrefix)\(todoId)",
          content: content,
          trigger: trigger
        )
        UNUserNotificationCenter.current().add(snoozeRequest)
      }
    case Self.actionEditNote, Self.actionTodoOpen, UNNotificationDefaultActionIdentifier:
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
    let isTodoAlert = Self.isOdotTodoNotification(notification)
    if #available(iOS 14.0, *) {
      completionHandler(isTodoAlert ? [.banner, .list, .sound] : [.banner, .list])
    } else {
      completionHandler(isTodoAlert ? [.alert, .sound] : [.alert])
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
