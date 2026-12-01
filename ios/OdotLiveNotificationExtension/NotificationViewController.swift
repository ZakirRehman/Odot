import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// Custom iOS `UNNotificationContentExtension` rendering ODOT's persistent
/// `#0E1324` frosted-glass card for `ODOT_LIVE_NOTE` notifications (Tier B
/// sideload & iOS 15.0–16.0 fallback).
final class NotificationViewController: UIViewController, UNNotificationContentExtension {
  private var hostingController: UIHostingController<OdotLiveNotificationCardView>?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    preferredContentSize = CGSize(width: view.bounds.width, height: 136)
  }

  func didReceive(_ notification: UNNotification) {
    let content = notification.request.content
    let userInfo = content.userInfo
    let fallback = OdotSharedNotePayload.load()

    let noteText = (userInfo["noteText"] as? String) ??
      (content.body.isEmpty ? fallback.noteText : content.body)
    let profileName = (userInfo["profileName"] as? String) ??
      (content.title.isEmpty ? fallback.profileName : content.title)

    let cardView = OdotLiveNotificationCardView(
      profileName: profileName,
      noteText: noteText
    )

    if let existing = hostingController {
      existing.rootView = cardView
    } else {
      let host = UIHostingController(rootView: cardView)
      host.view.backgroundColor = .clear
      host.view.translatesAutoresizingMaskIntoConstraints = false
      addChild(host)
      view.addSubview(host.view)
      NSLayoutConstraint.activate([
        host.view.topAnchor.constraint(equalTo: view.topAnchor),
        host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      ])
      host.didMove(toParent: self)
      hostingController = host
    }
  }
}

private struct OdotLiveNotificationCardView: View {
  let profileName: String
  let noteText: String

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        HStack(spacing: 5) {
          Circle()
            .fill(OdotExtensionPalette.studioCrimson)
            .frame(width: 7, height: 7)
            .shadow(color: OdotExtensionPalette.studioCrimson.opacity(0.8), radius: 5)
          Text("LIVE")
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.6)
            .foregroundColor(OdotExtensionPalette.pureFrostWhite)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
          Capsule()
            .fill(OdotExtensionPalette.studioCrimson.opacity(0.24))
            .overlay(
              Capsule()
                .strokeBorder(OdotExtensionPalette.studioCrimson.opacity(0.60), lineWidth: 0.8)
            )
        )

        Text(profileName)
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.85))
          .lineLimit(1)

        Spacer()

        Text("odot")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.45))
      }

      Text(noteText)
        .font(.system(size: 16, weight: .medium))
        .foregroundColor(OdotExtensionPalette.pureFrostWhite)
        .lineLimit(4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .fill(OdotExtensionPalette.obsidianNavy.opacity(0.92))
        .overlay(
          RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(
              LinearGradient(
                colors: [
                  OdotExtensionPalette.royalPurple.opacity(0.22),
                  OdotExtensionPalette.orchidMagenta.opacity(0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              )
            )
        )
        .overlay(
          RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(OdotExtensionPalette.glassBorderGradient, lineWidth: 1.0)
        )
    )
    .padding(10)
    .background(OdotExtensionPalette.obsidianNavy)
  }
}
