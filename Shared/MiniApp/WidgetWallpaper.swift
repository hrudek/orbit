import Foundation

// "Transparent" Home Screen widgets: WidgetKit always draws a container background, so a widget with
// `widgets.background: {"wallpaper": true}` draws the part of the Home Screen wallpaper behind it instead. The
// user calibrates once: widgets show a colored marker per family, Orbit finds them in a Home Screen screenshot,
// and crops a screenshot of the empty Home Screen at those rects. Everything here is pure geometry over pixels.

public struct PixelSize: Codable, Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct PixelRect: Codable, Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
}

/// Tightly packed 8-bit RGBA pixels, row by row from the top.
public struct PixelBuffer: Sendable {
    public let width: Int
    public let height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(rgba.count == width * height * 4)
        self.width = width
        self.height = height
        self.rgba = rgba
    }
}

/// The calibration pattern each Home Screen family draws: a saturated color far from typical wallpapers.
public enum WallpaperMarker {
    public static func color(for family: MiniAppWidgetFamily) -> (red: UInt8, green: UInt8, blue: UInt8)? {
        switch family {
        case .systemSmall: (255, 0, 255)
        case .systemMedium: (0, 255, 255)
        case .systemLarge: (255, 255, 0)
        default: nil
        }
    }

    /// Screenshots may be in Display P3 and are compressed, so a marker only has to be close to its color.
    static func family(red: UInt8, green: UInt8, blue: UInt8) -> MiniAppWidgetFamily? {
        let high: UInt8 = 180, low: UInt8 = 90
        switch (red >= high, green >= high, blue >= high, red <= low, green <= low, blue <= low) {
        case (true, _, true, _, true, _): return .systemSmall
        case (_, true, true, true, _, _): return .systemMedium
        case (true, true, _, _, _, true): return .systemLarge
        default: return nil
        }
    }
}

public struct WallpaperSlot: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var family: MiniAppWidgetFamily
    /// The widget's rect in a screenshot of `screen`, in pixels.
    public var rect: PixelRect
    public var screen: PixelSize
    public var row: Int
    public var column: Int
    /// Whether the screen has more than one column of this rect's left edges; else the name leaves it out.
    public var namesColumn: Bool

    public init(family: MiniAppWidgetFamily, rect: PixelRect, screen: PixelSize, row: Int, column: Int, namesColumn: Bool) {
        self.id = "\(screen.width)x\(screen.height).\(family.rawValue).r\(row)c\(column)"
        self.family = family
        self.rect = rect
        self.screen = screen
        self.row = row
        self.column = column
        self.namesColumn = namesColumn
    }

    var familyTitle: String {
        switch family {
        case .systemSmall: "Small"
        case .systemMedium: "Medium"
        case .systemLarge: "Large"
        default: family.rawValue
        }
    }

    public var name: String {
        namesColumn ? "\(familyTitle) · row \(row), column \(column)" : "\(familyTitle) · row \(row)"
    }
}

public enum WallpaperCalibration {
    public struct Marker: Hashable, Sendable {
        public var family: MiniAppWidgetFamily
        public var rect: PixelRect
    }

    /// Finds the calibration markers: connected areas of one marker color that fill most of their bounding box
    /// (the system rounds widget corners) and have the family's shape.
    public static func markers(in buffer: PixelBuffer) -> [Marker] {
        let families: [MiniAppWidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        var labels = [UInt8](repeating: 0, count: buffer.width * buffer.height)
        for index in labels.indices {
            let offset = index * 4
            if let family = WallpaperMarker.family(red: buffer.rgba[offset], green: buffer.rgba[offset + 1], blue: buffer.rgba[offset + 2]) {
                labels[index] = UInt8(families.firstIndex(of: family)! + 1)
            }
        }
        let minimumSide = max(8, min(buffer.width, buffer.height) / 12)
        var markers: [Marker] = []
        var stack: [Int] = []
        for start in labels.indices where labels[start] != 0 && labels[start] != .max {
            let label = labels[start]
            labels[start] = .max
            stack.append(start)
            var count = 0
            var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
            while let index = stack.popLast() {
                count += 1
                let x = index % buffer.width, y = index / buffer.width
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                func visit(_ next: Int) {
                    if labels[next] == label {
                        labels[next] = .max
                        stack.append(next)
                    }
                }
                if x > 0 { visit(index - 1) }
                if x < buffer.width - 1 { visit(index + 1) }
                if y > 0 { visit(index - buffer.width) }
                if y < buffer.height - 1 { visit(index + buffer.width) }
            }
            let rect = PixelRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
            let family = families[Int(label) - 1]
            guard min(rect.width, rect.height) >= minimumSide,
                  Double(count) >= 0.75 * Double(rect.width * rect.height),
                  shapeFits(family, rect) else { continue }
            markers.append(Marker(family: family, rect: rect))
        }
        return markers
    }

    static func shapeFits(_ family: MiniAppWidgetFamily, _ rect: PixelRect) -> Bool {
        let aspect = Double(rect.width) / Double(rect.height)
        return switch family {
        case .systemMedium: (1.7...2.7).contains(aspect)
        default: (0.75...1.33).contains(aspect)
        }
    }

    /// Names the markers by grid position: rows from the top edges of all markers, columns from their left edges.
    public static func slots(for markers: [Marker], screen: PixelSize) -> [WallpaperSlot] {
        guard let unit = markers.map({ min($0.rect.width, $0.rect.height) }).min() else { return [] }
        let tolerance = max(1, unit / 3)
        let rows = clusters(markers.map(\.rect.y), tolerance: tolerance)
        let columns = clusters(markers.map(\.rect.x), tolerance: tolerance)
        var seen = Set<String>()
        return markers
            .map { marker in
                WallpaperSlot(family: marker.family, rect: marker.rect, screen: screen,
                              row: index(of: marker.rect.y, in: rows, tolerance: tolerance),
                              column: index(of: marker.rect.x, in: columns, tolerance: tolerance),
                              namesColumn: columns.count > 1)
            }
            .sorted { ($0.row, $0.column, $0.rect.width) < ($1.row, $1.column, $1.rect.width) }
            .filter { seen.insert($0.id).inserted }
    }

    private static func clusters(_ values: [Int], tolerance: Int) -> [Int] {
        var starts: [Int] = []
        for value in values.sorted() where starts.last.map({ value - $0 > tolerance }) ?? true {
            starts.append(value)
        }
        return starts
    }

    private static func index(of value: Int, in starts: [Int], tolerance: Int) -> Int {
        (starts.lastIndex { value >= $0 - tolerance } ?? 0) + 1
    }

    /// Where `rect`, found in a screenshot of `screen`, lies in a wallpaper screenshot of `wallpaper`: the same
    /// rect, or scaled when the wallpaper screenshot was resized. Nil when it is of another screen or orientation.
    public static func cropRect(_ rect: PixelRect, screen: PixelSize, wallpaper: PixelSize) -> PixelRect? {
        guard screen.width > 0, screen.height > 0, wallpaper.width > 0, wallpaper.height > 0 else { return nil }
        let scaleX = Double(wallpaper.width) / Double(screen.width)
        let scaleY = Double(wallpaper.height) / Double(screen.height)
        guard abs(scaleX - scaleY) <= 0.01 * max(scaleX, scaleY) else { return nil }
        let x = max(0, Int((Double(rect.x) * scaleX).rounded()))
        let y = max(0, Int((Double(rect.y) * scaleY).rounded()))
        let maxX = min(wallpaper.width, Int((Double(rect.maxX) * scaleX).rounded()))
        let maxY = min(wallpaper.height, Int((Double(rect.maxY) * scaleY).rounded()))
        guard maxX > x, maxY > y else { return nil }
        return PixelRect(x: x, y: y, width: maxX - x, height: maxY - y)
    }

    /// Home Screen grids of iPhones whose geometry is known (portrait), for screenshots without markers.
    struct KnownGrid {
        var small: Int, medium: Int, large: Int
        var left: Int, right: Int
        var rows: [Int]
    }

    static let knownGrids: [PixelSize: KnownGrid] = [
        PixelSize(width: 1170, height: 2532): KnownGrid(small: 474, medium: 1014, large: 1062, left: 78, right: 618, rows: [231, 819, 1407]),
        PixelSize(width: 1179, height: 2556): KnownGrid(small: 474, medium: 1017, large: 1062, left: 81, right: 624, rows: [230, 828, 1426]),
        PixelSize(width: 1284, height: 2778): KnownGrid(small: 510, medium: 1092, large: 1146, left: 96, right: 678, rows: [246, 882, 1518]),
        PixelSize(width: 1290, height: 2796): KnownGrid(small: 510, medium: 1092, large: 1146, left: 99, right: 681, rows: [246, 888, 1530]),
    ]

    /// All slots of a known iPhone screen, or nil for other screens (such as the iPhone Duo's).
    public static func knownSlots(screen: PixelSize) -> [WallpaperSlot]? {
        guard let grid = knownGrids[screen] else { return nil }
        var slots: [WallpaperSlot] = []
        for (row, y) in grid.rows.enumerated() {
            for (column, x) in [grid.left, grid.right].enumerated() {
                slots.append(WallpaperSlot(family: .systemSmall, rect: PixelRect(x: x, y: y, width: grid.small, height: grid.small),
                                           screen: screen, row: row + 1, column: column + 1, namesColumn: true))
            }
            slots.append(WallpaperSlot(family: .systemMedium, rect: PixelRect(x: grid.left, y: y, width: grid.medium, height: grid.small),
                                       screen: screen, row: row + 1, column: 1, namesColumn: false))
            if row < 2 {
                slots.append(WallpaperSlot(family: .systemLarge, rect: PixelRect(x: grid.left, y: y, width: grid.medium, height: grid.large),
                                           screen: screen, row: row + 1, column: 1, namesColumn: false))
            }
        }
        return slots
    }
}

/// Calibrated slots and their wallpaper crops (PNG) in the App Group container, shared with the widgets.
public struct WidgetWallpaperStore: Sendable {
    public struct State: Codable, Hashable, Sendable {
        public var slots: [WallpaperSlot] = []
        /// While set, widgets with a wallpaper background draw their family's marker instead.
        public var calibrating = false

        public init(slots: [WallpaperSlot] = [], calibrating: Bool = false) {
            self.slots = slots
            self.calibrating = calibrating
        }
    }

    public static let shared = WidgetWallpaperStore(directory: OrbitShared.containerURL.appending(path: "WidgetWallpaper", directoryHint: .isDirectory))

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var stateURL: URL { directory.appending(path: "slots.json") }

    public func load() -> State {
        (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    public func save(_ state: State) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
    }

    public func cropURL(slot id: String, dark: Bool) -> URL {
        directory.appending(path: "\(id)-\(dark ? "dark" : "light").png")
    }

    public func saveCrop(_ png: Data, slot id: String, dark: Bool) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: cropURL(slot: id, dark: dark), options: .atomic)
    }

    public func hasCrop(slot id: String, dark: Bool) -> Bool {
        FileManager.default.fileExists(atPath: cropURL(slot: id, dark: dark).path)
    }

    public func reset() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}

/// What a Home Screen widget draws behind its content.
public enum WidgetWallpaperState: Hashable, Sendable {
    /// The manifest's fallback fill or the default background.
    case fallback
    /// The family's calibration marker, so Orbit can find the widget in a screenshot.
    case calibrating
    /// PNG crops of the wallpaper behind the widget; dark is nil when only the light one was picked.
    case crop(light: Data, dark: Data?)
}

extension WidgetWallpaperStore {
    public func state(slot id: String?, family: MiniAppWidgetFamily, wallpaper: MiniAppWallpaper?) -> WidgetWallpaperState {
        guard wallpaper != nil, !family.isAccessory else { return .fallback }
        let saved = load()
        if saved.calibrating { return .calibrating }
        guard let id, saved.slots.contains(where: { $0.id == id && $0.family == family }),
              let light = try? Data(contentsOf: cropURL(slot: id, dark: false)) else { return .fallback }
        return .crop(light: light, dark: try? Data(contentsOf: cropURL(slot: id, dark: true)))
    }

    /// Slot names for the widget's Position picker; with several calibrated screens (the iPhone Duo's two
    /// displays) each name says which screen it is on.
    public static func titles(of slots: [WallpaperSlot]) -> [String: String] {
        let screens = Set(slots.map(\.screen))
        return Dictionary(slots.map { slot in
            (slot.id, screens.count > 1 ? "\(slot.name) · \(slot.screen.width)×\(slot.screen.height)" : slot.name)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Replaces the slots and crops of the screens in `slots`, keeping other screens' slots and crops, and ends
    /// the calibration.
    public func replaceSlots(with slots: [WallpaperSlot]) throws {
        var state = load()
        let screens = Set(slots.map(\.screen))
        for old in state.slots where screens.contains(old.screen) {
            try? FileManager.default.removeItem(at: cropURL(slot: old.id, dark: false))
            try? FileManager.default.removeItem(at: cropURL(slot: old.id, dark: true))
        }
        state.slots = state.slots.filter { !screens.contains($0.screen) } + slots
        state.calibrating = false
        try save(state)
    }
}
