import Foundation

enum OrbitWallpaper: String, CaseIterable, Identifiable, Sendable {
    case bergsee, orbit, dunes, coast, aurora

    static let `default` = OrbitWallpaper.bergsee

    var id: Self { self }

    var title: String {
        switch self {
        case .bergsee: "Bergsee"
        case .orbit: "Orbit"
        case .dunes: "Dunes"
        case .coast: "Coast"
        case .aurora: "Aurora"
        }
    }

    var summary: String {
        switch self {
        case .bergsee: "Lake and mountains at dusk and blue hour"
        case .orbit: "Ringed planet and moon, like the app icon"
        case .dunes: "Dunes at golden hour, moonlit at night"
        case .coast: "Sea cliff with a sun or moon path"
        case .aurora: "Pastel by day, northern lights at night"
        }
    }

    func assetName(display: WallpaperDisplay, night: Bool) -> String {
        "wallpaper-\(rawValue)-\(display.rawValue)-\(night ? "night" : "light")"
    }
}

enum WallpaperDisplay: String, CaseIterable, Sendable {
    case outer, inner

    init(width: Double, height: Double) {
        self = width > height ? .inner : .outer
    }
}

enum WallpaperChoice: Hashable, Sendable, RawRepresentable {
    case automatic
    case motif(OrbitWallpaper)
    case photo

    init(rawValue: String) {
        switch rawValue {
        case "photo": self = .photo
        default: self = OrbitWallpaper(rawValue: rawValue).map(Self.motif) ?? .automatic
        }
    }

    var rawValue: String {
        switch self {
        case .automatic: ""
        case .motif(let wallpaper): wallpaper.rawValue
        case .photo: "photo"
        }
    }
}

enum ResolvedWallpaper: Hashable, Sendable {
    case asset(String)
    case photo
}

enum Appearance {
    static let wallpaperKey = "OrbitWallpaper"

    static func wallpaper(for choice: WallpaperChoice) -> OrbitWallpaper {
        if case .motif(let wallpaper) = choice { wallpaper } else { .default }
    }

    static func resolve(choice: WallpaperChoice, hasPhoto: Bool, display: WallpaperDisplay, night: Bool) -> ResolvedWallpaper {
        if choice == .photo, hasPhoto { return .photo }
        return .asset(wallpaper(for: choice).assetName(display: display, night: night))
    }

    static func wallpaperChoice(in defaults: UserDefaults) -> WallpaperChoice {
        WallpaperChoice(rawValue: defaults.string(forKey: wallpaperKey) ?? "")
    }

    static func setWallpaperChoice(_ choice: WallpaperChoice, in defaults: UserDefaults) {
        defaults.set(choice.rawValue, forKey: wallpaperKey)
    }
}

struct WallpaperPhotoStore: Sendable {
    let url: URL

    init(directory: URL) {
        url = directory.appending(path: "Wallpaper", directoryHint: .isDirectory).appending(path: "photo.jpg")
    }

    static var standard: WallpaperPhotoStore {
        WallpaperPhotoStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    func save(_ data: Data) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func load() -> Data? {
        try? Data(contentsOf: url)
    }

    func remove() throws {
        guard exists else { return }
        try FileManager.default.removeItem(at: url)
    }
}
