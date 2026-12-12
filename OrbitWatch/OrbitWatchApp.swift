import SwiftUI

@main
struct OrbitWatchApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                VStack(spacing: 8) {
                    Image(systemName: "circle.hexagongrid")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                    Text("Orbit")
                        .font(.headline)
                    Text("Mini-Apps folgen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
