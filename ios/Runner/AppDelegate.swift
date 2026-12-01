import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var voiceChannel: FlutterMethodChannel?
  private var siriObserver: NSObjectProtocol?
  private var voiceOrbObserver: NSObjectProtocol?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(
      name: "com.alldotstudios.odot/voice_bridge",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "consumePendingVoiceEvent":
        result(OdotVoicePendingStore.consumePendingPayload())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.voiceChannel = channel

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
    if url.scheme?.lowercased() == "odot", url.host?.lowercased() == "voice" {
      OdotVoicePendingStore.markLaunchVoiceOrb()
      return true
    }
    return super.application(app, open: url, options: options)
  }
}
