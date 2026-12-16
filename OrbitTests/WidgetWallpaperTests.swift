import Foundation
import Testing

struct WidgetWallpaperTests {
    static func manifest(background: String) throws -> MiniAppManifest {
        let json = """
        {"formatVersion": 2, "id": "w", "name": "W", "symbol": "cloud", "tint": "blue", "version": 1, "dataBindings": [],
         "widgets": {"systemSmall": {"type": "text", "text": "Hi"}, "background": \(background)}}
        """
        return try MiniAppManifest.decode(Data(json.utf8))
    }

    static func issues(background: String) throws -> [String] {
        MiniAppValidator.issues(in: try manifest(background: background)).map(\.description)
    }

    @Test func decodesTheWallpaperBackgroundWithItsFallback() throws {
        let plain = try Self.manifest(background: #"{"wallpaper": true}"#)
        #expect(plain.widgets.wallpaper == MiniAppWallpaper())
        #expect(plain.widgets.background == nil)
        #expect(MiniAppValidator.issues(in: plain).isEmpty)

        let full = try Self.manifest(background: ##"{"wallpaper": true, "dim": 0.25, "fallback": {"colors": ["#1E1E2E", "black"]}}"##)
        let fallback = MiniAppFill.gradient(.init(colors: [.hex(0x1E1E2E), .named(.black)]))
        #expect(full.widgets.wallpaper == MiniAppWallpaper(dim: 0.25, fallback: fallback))
        #expect(full.widgets.background == fallback)
        #expect(MiniAppValidator.issues(in: full).isEmpty)
        #expect(try MiniAppManifest.decode(full.encoded()) == full)
        #expect(String(decoding: try full.encoded(), as: UTF8.self).contains("\"wallpaper\""))
    }

    @Test func rejectsABadDimOrFallback() throws {
        #expect(try Self.issues(background: #"{"wallpaper": true, "dim": 0.8}"#) == ["widgets.background.dim: must be 0 to 0.6"])
        #expect(try Self.issues(background: #"{"wallpaper": true, "dim": -0.1}"#) == ["widgets.background.dim: must be 0 to 0.6"])
        #expect(try Self.issues(background: ##"{"wallpaper": true, "fallback": {"colors": ["#1E1E2E"]}}"##) == [
            "widgets.background.fallback.colors: a gradient needs 2 to 4 colors",
        ])
        func unreadable(_ field: String) -> [String] { ["widgets.background\(field): \(MiniAppValidator.unreadableMessage)"] }
        #expect(try Self.issues(background: ##"{"wallpaper": true, "fallback": "#12345"}"##) == unreadable(".fallback"))
        #expect(try Self.issues(background: #"{"wallpaper": true, "dim": "dark"}"#) == unreadable(".dim"))
        #expect(try Self.issues(background: #"{"wallpaper": false}"#) == unreadable(".wallpaper"))
        #expect(try Self.issues(background: #"{"image": "wall.png"}"#) == unreadable(""))
    }

    @Test func fillBackgroundsAndOldManifestsAreUnchanged() throws {
        let fill = try Self.manifest(background: #""black""#)
        #expect(fill.widgets.background == .color(.named(.black)) && fill.widgets.wallpaper == nil)
        let steps = try Fixtures.stepsManifest()
        #expect(steps.widgets.wallpaper == nil)
        #expect(!String(decoding: try steps.encoded(), as: UTF8.self).contains("wallpaper"))
        #expect(try MiniAppManifest.decode(steps.encoded()) == steps)
    }

    static let screen = PixelSize(width: 400, height: 800)
    static let small = (left: PixelRect(x: 20, y: 40, width: 150, height: 150), right: PixelRect(x: 230, y: 40, width: 150, height: 150))
    static let medium = PixelRect(x: 20, y: 230, width: 360, height: 150)
    static let large = PixelRect(x: 20, y: 420, width: 360, height: 360)

    static func screenshot() -> PixelBuffer {
        var buffer = PixelBuffer(width: screen.width, height: screen.height, fill: (40, 90, 160))
        // Wallpaper detail in a marker color that is too small or the wrong shape to be a widget.
        buffer.fill(PixelRect(x: 190, y: 200, width: 12, height: 12), red: 255, green: 0, blue: 255)
        buffer.fill(PixelRect(x: 0, y: 0, width: 400, height: 20), red: 0, green: 255, blue: 255)
        buffer.fill(small.left, red: 250, green: 30, blue: 240)
        buffer.fill(small.right, red: 255, green: 0, blue: 255)
        buffer.fill(PixelRect(x: 290, y: 105, width: 30, height: 20), red: 255, green: 255, blue: 255)
        buffer.fill(medium, red: 10, green: 240, blue: 250)
        buffer.fill(large, red: 255, green: 250, blue: 0)
        // Rounded corners: the system masks them, so the marker does not fill its bounding box.
        for rect in [small.left, small.right, medium, large] {
            for corner in [(rect.x, rect.y), (rect.maxX - 8, rect.y), (rect.x, rect.maxY - 8), (rect.maxX - 8, rect.maxY - 8)] {
                buffer.fill(PixelRect(x: corner.0, y: corner.1, width: 8, height: 8), red: 40, green: 90, blue: 160)
            }
        }
        return buffer
    }

    @Test func findsTheMarkersOfEachFamily() {
        let markers = WallpaperCalibration.markers(in: Self.screenshot())
        #expect(Set(markers) == [
            .init(family: .systemSmall, rect: Self.small.left),
            .init(family: .systemSmall, rect: Self.small.right),
            .init(family: .systemMedium, rect: Self.medium),
            .init(family: .systemLarge, rect: Self.large),
        ])
        #expect(WallpaperCalibration.markers(in: PixelBuffer(width: 50, height: 50, fill: (255, 255, 255))).isEmpty)
    }

    @Test func namesSlotsByRowAndColumn() {
        let slots = WallpaperCalibration.slots(for: WallpaperCalibration.markers(in: Self.screenshot()), screen: Self.screen)
        #expect(slots.map(\.name) == ["Small · row 1, column 1", "Small · row 1, column 2", "Medium · row 2, column 1", "Large · row 3, column 1"])
        #expect(slots.map(\.id) == ["400x800.systemSmall.r1c1", "400x800.systemSmall.r1c2", "400x800.systemMedium.r2c1", "400x800.systemLarge.r3c1"])
        #expect(slots[1].rect == Self.small.right)

        let column = WallpaperCalibration.slots(for: [.init(family: .systemMedium, rect: Self.medium)], screen: Self.screen)
        #expect(column.map(\.name) == ["Medium · row 1"])
    }

    @Test func cropsTheSameRectOrAScaledOne() {
        let rect = PixelRect(x: 81, y: 230, width: 474, height: 474)
        let screen = PixelSize(width: 1179, height: 2556)
        #expect(WallpaperCalibration.cropRect(rect, screen: screen, wallpaper: screen) == rect)
        #expect(WallpaperCalibration.cropRect(rect, screen: screen, wallpaper: PixelSize(width: 393, height: 852))
            == PixelRect(x: 27, y: 77, width: 158, height: 158))
        #expect(WallpaperCalibration.cropRect(rect, screen: screen, wallpaper: PixelSize(width: 2556, height: 1179)) == nil)
        #expect(WallpaperCalibration.cropRect(PixelRect(x: 1100, y: 2500, width: 200, height: 200), screen: screen, wallpaper: screen)
            == PixelRect(x: 1100, y: 2500, width: 79, height: 56))
    }

    @Test func knowsTheGridOfCommonIPhones() throws {
        let slots = try #require(WallpaperCalibration.knownSlots(screen: PixelSize(width: 1179, height: 2556)))
        #expect(slots.filter { $0.family == .systemSmall }.count == 6)
        #expect(slots.filter { $0.family == .systemMedium }.count == 3)
        #expect(slots.filter { $0.family == .systemLarge }.map(\.name) == ["Large · row 1", "Large · row 2"])
        #expect(slots.first { $0.id == "1179x2556.systemSmall.r2c2" }?.rect == PixelRect(x: 624, y: 828, width: 474, height: 474))
        #expect(WallpaperCalibration.knownSlots(screen: PixelSize(width: 2000, height: 1407)) == nil)
    }

    @Test func storesSlotsAndCropsPerAppearance() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "wallpaper-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetWallpaperStore(directory: directory)
        #expect(store.load() == .init())
        let slot = WallpaperSlot(family: .systemSmall, rect: Self.small.left, screen: Self.screen, row: 1, column: 1, namesColumn: true)
        try store.save(.init(slots: [slot], calibrating: true))
        #expect(store.load() == .init(slots: [slot], calibrating: true))

        try store.saveCrop(Data("light".utf8), slot: slot.id, dark: false)
        #expect(store.hasCrop(slot: slot.id, dark: false) && !store.hasCrop(slot: slot.id, dark: true))
        try store.reset()
        #expect(store.load() == .init())
        #expect(!store.hasCrop(slot: slot.id, dark: false))
    }
}

extension WidgetWallpaperTests {
    @Test func widgetsUseTheCropOfTheirPositionAndFamily() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "wallpaper-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetWallpaperStore(directory: directory)
        let wallpaper = MiniAppWallpaper()
        let inner = WallpaperCalibration.slots(for: WallpaperCalibration.markers(in: Self.screenshot()), screen: Self.screen)
        try store.replaceSlots(with: inner)
        let small = inner[0].id
        #expect(store.state(slot: small, family: .systemSmall, wallpaper: wallpaper) == .fallback)
        try store.saveCrop(Data("light".utf8), slot: small, dark: false)
        #expect(store.state(slot: small, family: .systemSmall, wallpaper: wallpaper) == .crop(light: Data("light".utf8), dark: nil))
        #expect(store.state(slot: small, family: .systemMedium, wallpaper: wallpaper) == .fallback)
        #expect(store.state(slot: small, family: .systemSmall, wallpaper: nil) == .fallback)
        #expect(store.state(slot: nil, family: .systemSmall, wallpaper: wallpaper) == .fallback)
        #expect(store.state(slot: small, family: .accessoryRectangular, wallpaper: wallpaper) == .fallback)

        var state = store.load()
        state.calibrating = true
        try store.save(state)
        #expect(store.state(slot: nil, family: .systemLarge, wallpaper: wallpaper) == .calibrating)

        // A second screen keeps the first one's slots and crops; recalibrating the first drops its crops.
        let outer = WallpaperSlot(family: .systemSmall, rect: Self.small.left, screen: PixelSize(width: 1080, height: 2400),
                                  row: 1, column: 1, namesColumn: true)
        try store.replaceSlots(with: [outer])
        #expect(store.load() == .init(slots: inner + [outer], calibrating: false))
        #expect(store.hasCrop(slot: small, dark: false))
        #expect(WidgetWallpaperStore.titles(of: store.load().slots)[outer.id] == "Small · row 1, column 1 · 1080×2400")
        try store.replaceSlots(with: inner)
        #expect(!store.hasCrop(slot: small, dark: false))
        #expect(WidgetWallpaperStore.titles(of: inner)[small] == "Small · row 1, column 1")
    }
}

extension PixelBuffer {
    init(width: Int, height: Int, fill: (red: UInt8, green: UInt8, blue: UInt8)) {
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for offset in stride(from: 0, to: rgba.count, by: 4) {
            rgba[offset] = fill.red
            rgba[offset + 1] = fill.green
            rgba[offset + 2] = fill.blue
        }
        self.init(width: width, height: height, rgba: rgba)
    }

    mutating func fill(_ rect: PixelRect, red: UInt8, green: UInt8, blue: UInt8) {
        for y in max(0, rect.y)..<min(height, rect.maxY) {
            for x in max(0, rect.x)..<min(width, rect.maxX) {
                let offset = (y * width + x) * 4
                rgba.replaceSubrange(offset..<offset + 4, with: [red, green, blue, 255])
            }
        }
    }
}
