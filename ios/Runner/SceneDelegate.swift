import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    handleVoiceURLContexts(connectionOptions.urlContexts)
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    handleVoiceURLContexts(URLContexts)
    super.scene(scene, openURLContexts: URLContexts)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    OdotVoicePendingStore.repostPendingNotificationsIfNeeded()
  }

  private func handleVoiceURLContexts(_ urlContexts: Set<UIOpenURLContext>) {
    for context in urlContexts {
      let url = context.url
      if url.scheme?.lowercased() == "odot" {
        if url.host?.lowercased() == "voice" {
          OdotVoicePendingStore.markLaunchVoiceOrb()
        } else {
          OdotVoicePendingStore.markDeepLinkLaunch()
        }
      }
    }
  }
}
