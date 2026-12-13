// swift-tools-version: 6.0
// Linux build of the app's pure logic and its tests, with the open-source Swift toolchain only.
// Mirrors the OrbitTests target in project.yml: the app sources are compiled into the test target,
// so the tests need no `@testable import`. Apple-only code sits behind `#if canImport(...)`.
// Run it with .github/orbit/linux-test.sh.
import Foundation
import PackageDescription

/// App sources without Apple-only frameworks. A new file in these folders is picked up on its own.
let logic = [
    "Shared",
    "Orbit/AI",
    "Orbit/Executor",
    "Orbit/Navigation.swift",
    "Orbit/SetupState.swift",
]
let sources = logic + ["OrbitTests"]

/// Everything else in the repository root and in Orbit/. SwiftPM would otherwise pick up
/// resources such as asset catalogs from the whole target path.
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
