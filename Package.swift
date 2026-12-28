// swift-tools-version: 6.0
import Foundation
import PackageDescription

let logic = [
    "Shared",
    "Orbit/AI",
    "Orbit/Design/Appearance.swift",
    "Orbit/Design/AppPins.swift",
    "Orbit/Executor",
    "Orbit/Fleet",
    "Orbit/Logs",
    "Orbit/Navigation.swift",
    "Orbit/SetupState.swift",
    "Orbit/WebRuntime",
    "Orbit/Shortcuts",
    "Orbit/SystemData/DataPermissions.swift",
    "Orbit/SystemData/DemoSystemDataReaders.swift",
    "Orbit/SystemData/SystemDataProvider.swift",
    "Orbit/Terminal",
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
    // The same versions as `packages` in project.yml; Package.resolved pins what they depend on.
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio-ssh.git", exact: "0.15.5"),
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1"),
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "5.4.0"),
    ],
    targets: [
        .testTarget(
            name: "OrbitTests",
            dependencies: [
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "NIOWebSocket", package: "swift-nio"),
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            path: ".",
            exclude: excluded,
            sources: sources
        ),
    ]
)
