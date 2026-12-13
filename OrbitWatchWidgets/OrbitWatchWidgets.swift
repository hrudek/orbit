import SwiftUI
import WidgetKit

/// The complication shares the iPhone widget's code (`OrbitWidgets/MiniAppWidget.swift`) and reads the
/// mini-apps and values the watch app stored after its last sync with the phone.
@main
struct OrbitWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        MiniAppWidget()
    }
}
