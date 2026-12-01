import SwiftUI
import WidgetKit

#if canImport(ActivityKit)
import ActivityKit

@available(iOSApplicationExtension 16.1, *)
struct OdotLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: OdotNoteAttributes.self) { context in
      OdotLiveLockScreenBanner(
        profileName: context.attributes.profileName,
        noteText: context.state.noteText
      )
      .activityBackgroundTint(Color.clear)
      .activitySystemActionForegroundColor(OdotExtensionPalette.pureFrostWhite)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 5) {
            Circle()
              .fill(OdotExtensionPalette.studioCrimson)
              .frame(width: 7, height: 7)
              .shadow(color: OdotExtensionPalette.studioCrimson.opacity(0.75), radius: 4)
            Text("LIVE")
              .font(.system(size: 10, weight: .bold))
              .foregroundColor(OdotExtensionPalette.pureFrostWhite)
            Text("• \(context.attributes.profileName)")
              .font(.system(size: 11, weight: .medium))
              .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.75))
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          if let voiceUrl = URL(string: "odot://voice") {
            Link(destination: voiceUrl) {
              Image(systemName: "mic.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OdotExtensionPalette.pureFrostWhite)
                .padding(6)
                .background(
                  Circle()
                    .fill(OdotExtensionPalette.electricViolet.opacity(0.40))
                    .overlay(
                      Circle()
                        .strokeBorder(OdotExtensionPalette.glassBorderGradient, lineWidth: 0.8)
                    )
                )
            }
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          Text(context.state.noteText)
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(OdotExtensionPalette.pureFrostWhite)
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
      } compactLeading: {
        HStack(spacing: 4) {
          Circle()
            .fill(OdotExtensionPalette.studioCrimson)
            .frame(width: 7, height: 7)
          Text("odot")
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(OdotExtensionPalette.pureFrostWhite)
        }
      } compactTrailing: {
        Text(context.state.noteText)
          .font(.system(size: 11, weight: .regular))
          .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.88))
          .lineLimit(1)
          .frame(maxWidth: 90)
      } minimal: {
        Circle()
          .fill(OdotExtensionPalette.studioCrimson)
          .frame(width: 8, height: 8)
      }
      .widgetURL(URL(string: "odot://open"))
      .keylineTint(OdotExtensionPalette.orchidMagenta)
    }
  }
}

@available(iOSApplicationExtension 16.1, *)
private struct OdotLiveLockScreenBanner: View {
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
          .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.82))
          .lineLimit(1)

        Spacer()

        if let openUrl = URL(string: "odot://open") {
          Link(destination: openUrl) {
            Image(systemName: "pencil")
              .font(.system(size: 11, weight: .semibold))
              .foregroundColor(OdotExtensionPalette.pureFrostWhite)
              .frame(width: 26, height: 26)
              .background(Circle().fill(Color.white.opacity(0.12)))
          }
        }

        if let voiceUrl = URL(string: "odot://voice") {
          Link(destination: voiceUrl) {
            Image(systemName: "mic.fill")
              .font(.system(size: 11, weight: .semibold))
              .foregroundColor(OdotExtensionPalette.pureFrostWhite)
              .frame(width: 26, height: 26)
              .background(
                Circle()
                  .fill(OdotExtensionPalette.electricViolet.opacity(0.38))
                  .overlay(
                    Circle()
                      .strokeBorder(OdotExtensionPalette.glassBorderGradient, lineWidth: 0.8)
                  )
              )
          }
        }
      }

      Text(noteText)
        .font(.system(size: 16, weight: .medium))
        .foregroundColor(OdotExtensionPalette.pureFrostWhite)
        .lineLimit(4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(14)
    .background(
      ZStack {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(.ultraThinMaterial)
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(OdotExtensionPalette.obsidianNavy.opacity(0.80))
      }
      .overlay(
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .strokeBorder(OdotExtensionPalette.glassBorderGradient, lineWidth: 1.0)
      )
    )
    .padding(.horizontal, 4)
  }
}
#endif
