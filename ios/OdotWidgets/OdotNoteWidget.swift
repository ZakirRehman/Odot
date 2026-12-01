import SwiftUI
import WidgetKit

struct OdotNoteEntry: TimelineEntry {
  let date: Date
  let payload: OdotSharedNotePayload
}

struct OdotNoteTimelineProvider: TimelineProvider {
  func placeholder(in context: Context) -> OdotNoteEntry {
    OdotNoteEntry(
      date: Date(),
      payload: OdotSharedNotePayload(
        noteText: "Pick up parcel after lunch",
        profileName: "Personal",
        isLive: true,
        themeId: "studio_obsidian",
        updatedAtIso: ""
      )
    )
  }

  func getSnapshot(in context: Context, completion: @escaping (OdotNoteEntry) -> Void) {
    completion(OdotNoteEntry(date: Date(), payload: OdotSharedNotePayload.load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<OdotNoteEntry>) -> Void) {
    let entry = OdotNoteEntry(date: Date(), payload: OdotSharedNotePayload.load())
    let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
    completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
  }
}

struct OdotNoteWidget: Widget {
  let kind: String = "OdotNoteWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: OdotNoteTimelineProvider()) { entry in
      OdotNoteWidgetView(entry: entry)
    }
    .configurationDisplayName("ODOT Note")
    .description("Your single active ODOT note in translucent glass.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

struct OdotNoteWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: OdotNoteEntry

  private var noteBody: String {
    let trimmed = entry.payload.noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Tap to capture a quick thought..." : trimmed
  }

  private var isPlaceholder: Bool {
    !entry.payload.hasText
  }

  var body: some View {
    ZStack {
      glassCardBackground

      VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 10) {
        headerRow

        Text(noteBody)
          .font(.system(size: bodyFontSize, weight: .regular))
          .foregroundColor(
            isPlaceholder
              ? OdotExtensionPalette.pureFrostWhite.opacity(0.42)
              : OdotExtensionPalette.pureFrostWhite
          )
          .lineLimit(bodyLineLimit)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        footerRow
      }
      .padding(family == .systemSmall ? 12 : 16)
    }
    .widgetURL(URL(string: "odot://open"))
    .odotWidgetContainerBackground()
  }

  private var bodyFontSize: CGFloat {
    switch family {
    case .systemSmall:
      return 14
    case .systemMedium:
      return 16
    default:
      return 18
    }
  }

  private var bodyLineLimit: Int {
    switch family {
    case .systemSmall:
      return 4
    case .systemMedium:
      return 4
    default:
      return 10
    }
  }

  private var headerRow: some View {
    HStack(spacing: 6) {
      Text(entry.payload.profileName)
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.92))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
          Capsule()
            .fill(OdotExtensionPalette.royalPurple.opacity(0.35))
            .overlay(
              Capsule()
                .strokeBorder(OdotExtensionPalette.glassBorderGradient(opacity: 0.65), lineWidth: 0.8)
            )
        )

      Spacer(minLength: 4)

      if entry.payload.isLive {
        HStack(spacing: 4) {
          Circle()
            .fill(OdotExtensionPalette.studioCrimson)
            .frame(width: 6, height: 6)
            .shadow(color: OdotExtensionPalette.studioCrimson.opacity(0.75), radius: 4)
          Text("LIVE")
            .font(.system(size: 10, weight: .bold))
            .tracking(0.5)
            .foregroundColor(OdotExtensionPalette.pureFrostWhite)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
          Capsule()
            .fill(OdotExtensionPalette.studioCrimson.opacity(0.20))
            .overlay(
              Capsule()
                .strokeBorder(OdotExtensionPalette.studioCrimson.opacity(0.55), lineWidth: 0.8)
            )
        )
      }
    }
  }

  private var footerRow: some View {
    HStack {
      Text("odot")
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundColor(OdotExtensionPalette.pureFrostWhite.opacity(0.45))

      Spacer()

      if let voiceUrl = URL(string: "odot://voice") {
        Link(destination: voiceUrl) {
          Image(systemName: "mic.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(OdotExtensionPalette.pureFrostWhite)
            .frame(width: 26, height: 26)
            .background(
              Circle()
                .fill(OdotExtensionPalette.electricViolet.opacity(0.35))
                .overlay(
                  Circle()
                    .strokeBorder(OdotExtensionPalette.glassBorderGradient(opacity: 0.75), lineWidth: 0.9)
                )
            )
        }
      }
    }
  }

  private var glassCardBackground: some View {
    ContainerRelativeShape()
      .fill(OdotExtensionPalette.obsidianNavy.opacity(0.92))
      .overlay(
        ContainerRelativeShape()
          .fill(
            LinearGradient(
              colors: [
                OdotExtensionPalette.royalPurple.opacity(0.24),
                OdotExtensionPalette.orchidMagenta.opacity(0.10)
              ],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )
      )
      .overlay(
        ContainerRelativeShape()
          .strokeBorder(OdotExtensionPalette.glassBorderGradient(opacity: 0.72), lineWidth: 1.0)
      )
  }
}

private extension View {
  @ViewBuilder
  func odotWidgetContainerBackground() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.containerBackground(for: .widget) {
        OdotExtensionPalette.obsidianNavy
      }
    } else {
      self
    }
  }
}
