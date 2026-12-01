import SwiftUI
import WidgetKit

@main
struct OdotWidgetsBundle: WidgetBundle {
  @WidgetBundleBuilder
  var body: some Widget {
    OdotNoteWidget()
    if #available(iOSApplicationExtension 16.1, *) {
      OdotLiveActivityWidget()
    }
    #if compiler(>=6.0)
    if #available(iOSApplicationExtension 18.0, *) {
      OdotVoiceControl()
    }
    #endif
  }
}
