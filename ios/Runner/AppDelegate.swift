import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var voiceChannel: FlutterMethodChannel?
  private let liveSurfaceBridge = LiveSurfaceBridge()
  private var backupBridge: BackupBridge?
  private var siriObserver: NSObjectProtocol?
  private var voiceOrbObserver: NSObjectProtocol?
  private var isObservingDarwinVoice = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    LiveSurfaceBridge.registerNotificationCategory(center: center)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let center = UNUserNotificationCenter.current()
    center.delegate = self
    LiveSurfaceBridge.registerNotificationCategory(center: center)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(
      name: "com.alldotstudios.odot/voice_bridge",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "consumePendingVoiceEvent":
        result(OdotVoicePendingStore.consumePendingPayload())
      case "consumePendingVoiceQueue":
        result(OdotVoicePendingStore.consumeBackgroundQueue())
      case "hasPendingDeepLink":
        result(OdotVoicePendingStore.hasPendingSystemLaunch())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.voiceChannel = channel

    liveSurfaceBridge.attach(to: messenger)

    let backupBridge = BackupBridge()
    backupBridge.attach(to: messenger)
    self.backupBridge = backupBridge

    if !isObservingDarwinVoice {
      let center = CFNotificationCenterGetDarwinNotifyCenter()
      let observer = Unmanaged.passUnretained(self).toOpaque()
      CFNotificationCenterAddObserver(
        center,
        observer,
        { _, _, _, _, _ in
          DispatchQueue.main.async {
            OdotVoicePendingStore.markLaunchVoiceOrb(postDarwin: false)
          }
        },
        OdotVoicePendingStore.darwinLaunchOrbNotificationName as CFString,
        nil,
        .deliverImmediately
      )
      isObservingDarwinVoice = true
    }

    if let existing = siriObserver {
      NotificationCenter.default.removeObserver(existing)
    }
    siriObserver = NotificationCenter.default.addObserver(
      forName: OdotVoicePendingStore.siriCapturedNotification,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      guard let transcript = notification.userInfo?["transcript"] as? String else { return }
      self?.voiceChannel?.invokeMethod(
        "siriCapturedNote",
        arguments: ["transcript": transcript]
      ) { response in
        if (response as? Bool) == true {
          OdotVoicePendingStore.clearTranscript()
        }
      }
    }

    if let existingOrb = voiceOrbObserver {
      NotificationCenter.default.removeObserver(existingOrb)
    }
    voiceOrbObserver = NotificationCenter.default.addObserver(
      forName: OdotVoicePendingStore.launchVoiceOrbNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.voiceChannel?.invokeMethod("launchVoiceOrb", arguments: nil) { response in
        if (response as? Bool) == true {
          OdotVoicePendingStore.clearLaunchVoiceOrb()
        }
      }
    }
  }

  deinit {
    if isObservingDarwinVoice {
      let center = CFNotificationCenterGetDarwinNotifyCenter()
      let observer = Unmanaged.passUnretained(self).toOpaque()
      CFNotificationCenterRemoveEveryObserver(center, observer)
    }
    if let siriObserver {
      NotificationCenter.default.removeObserver(siriObserver)
    }
    if let voiceOrbObserver {
      NotificationCenter.default.removeObserver(voiceOrbObserver)
    }
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme?.lowercased() == "odot" {
      if url.host?.lowercased() == "voice" {
        OdotVoicePendingStore.markLaunchVoiceOrb()
      } else {
        OdotVoicePendingStore.markDeepLinkLaunch()
      }
      return true
    }
    return super.application(app, open: url, options: options)
  }

  // MARK: - UNUserNotificationCenterDelegate

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if LiveSurfaceBridge.isOdotNotification(notification) {
      liveSurfaceBridge.userNotificationCenter(
        center,
        willPresent: notification,
        withCompletionHandler: completionHandler
      )
      return
    }
    super.userNotificationCenter(
      center,
      willPresent: notification,
      withCompletionHandler: completionHandler
    )
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if LiveSurfaceBridge.isOdotNotification(response.notification) {
      liveSurfaceBridge.handleNotificationResponse(
        response,
        completionHandler: completionHandler
      )
      return
    }
    super.userNotificationCenter(
      center,
      didReceive: response,
      withCompletionHandler: completionHandler
    )
  }
}
