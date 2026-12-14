// swift-tools-version: 6.0
import Foundation
import PackageDescription

let logic = [
    "Shared",
    "Orbit/AI",
    "Orbit/Design/Appearance.swift",
    "Orbit/Design/AppPins.swift",
    "Orbit/Executor",
    "Orbit/Logs",
    "Orbit/Navigation.swift",
    "Orbit/SetupState.swift",
    "Orbit/WebRuntime",
    "Orbit/Shortcuts",
    "Orbit/SystemData/DataPermissions.swift",
    "Orbit/SystemData/DemoSystemDataReaders.swift",
    "Orbit/SystemData/SystemDataProvider.swift",
    "Orbit/LegacyBuiltins.swift",
]
let sources = logic + ["OrbitTests"]

// SwiftPM picks up resources such as asset catalogs anywhere under the target path.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
func entries(_ folder: String) -> [String] {
    let path = folder.isEmpty ? root : root + "/" + folder
    let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    return names.map { folder.isEmpty ? $0 : folder + "/" + $0 }
}
let excluded = (entries("") + entries("Orbit")).filter { path in
    !sources.contains(path) && !sources.contains { $0.hasPrefix(path + "/") }
}.sorted()

let package = Package(
    name: "Orbit",
    platforms: [.macOS("26.0")],
    targets: [
        .testTarget(
            name: "OrbitTests",
            path: ".",
            exclude: excluded,
            sources: sources
        ),
    ]
)
