import CoreGraphics
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

/// Calibrates widgets with a wallpaper background: finds their positions in a screenshot with markers, then
/// crops screenshots of the empty Home Screen at those positions for the widgets to draw.
struct TransparentWidgetsScreen: View {
    let apps: [MiniAppManifest]
    @State private var saved = WidgetWallpaperStore.shared.load()
    @State private var markerItem: PhotosPickerItem?
    @State private var lightItem: PhotosPickerItem?
    @State private var darkItem: PhotosPickerItem?
    @State private var working = false
    @State private var result: String?
    private let store = WidgetWallpaperStore.shared

    var body: some View {
        OrbitList {
            Section {
                Steps([
                    "Add the widgets that should look transparent to the Home Screen. Their app needs a wallpaper background.",
                    "Turn on Show markers: those widgets turn into colored markers. Take a screenshot of the Home Screen and choose it under Positions.",
                    "Touch and hold the Home Screen until the icons jiggle, swipe to an empty page and take a screenshot. Choose it under Wallpaper.",
                    "Touch and hold each widget, tap Edit Widget and choose its Position.",
                ])
            } header: {
                Text("How it works")
            } footer: {
                Text(appsFooter)
            }
            Section {
                Toggle("Show markers", isOn: Binding { saved.calibrating } set: { setCalibrating($0) })
                PhotosPicker(selection: $markerItem, matching: .screenshots) {
                    Label("Choose the screenshot with markers", systemImage: "viewfinder")
                }
            } header: {
                Text("Positions")
            } footer: {
                Text("Orbit finds the markers in the screenshot and stops showing them. On the iPhone Duo, calibrate each display; positions are kept per screen.")
            }
            Section {
                PhotosPicker(selection: $lightItem, matching: .screenshots) {
                    Label("Light appearance", systemImage: "sun.max")
                }
                PhotosPicker(selection: $darkItem, matching: .screenshots) {
                    Label("Dark appearance (optional)", systemImage: "moon")
                }
            } header: {
                Text("Wallpaper")
            } footer: {
                Text("Take the screenshots on the same display and in the same orientation as the markers. Without a dark screenshot, widgets use the light one in dark mode.")
            }
            if !saved.slots.isEmpty {
                Section("Calibrated positions") {
                    let titles = WidgetWallpaperStore.titles(of: saved.slots)
                    ForEach(saved.slots) { slot in
                        LabeledContent(titles[slot.id] ?? slot.name, value: status(of: slot))
                    }
                    Button("Reset", systemImage: "trash", role: .destructive, action: reset)
                }
            }
        }
        .disabled(working)
        .overlay {
            if working { ProgressView() }
        }
        .onChange(of: markerItem) { _, item in
            guard let item else { return }
            markerItem = nil
            Task { await findPositions(item) }
        }
        .onChange(of: lightItem) { _, item in
            guard let item else { return }
            lightItem = nil
            Task { await cropWallpaper(item, dark: false) }
        }
        .onChange(of: darkItem) { _, item in
            guard let item else { return }
            darkItem = nil
            Task { await cropWallpaper(item, dark: true) }
        }
        .alert("Transparent widgets", isPresented: Binding { result != nil } set: { if !$0 { result = nil } }) {
            Button("OK") {}
        } message: {
            Text(result ?? "")
        }
    }

    private var appsFooter: String {
        let names = apps.filter { $0.widgets.wallpaper != nil }.map(\.name)
        return names.isEmpty
            ? "None of your apps uses a wallpaper background yet. Ask for a transparent widget when you build or change an app."
            : "Apps with a wallpaper background: \(names.formatted())."
    }

    private func status(of slot: WallpaperSlot) -> String {
        switch (store.hasCrop(slot: slot.id, dark: false), store.hasCrop(slot: slot.id, dark: true)) {
        case (true, true): "Light and dark"
        case (true, false): "Light"
        case (false, true): "Dark only"
        case (false, false): "No wallpaper yet"
        }
    }

    private func setCalibrating(_ on: Bool) {
        var state = store.load()
        state.calibrating = on
        do {
            try store.save(state)
        } catch {
            result = error.localizedDescription
        }
        saved = store.load()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func findPositions(_ item: PhotosPickerItem) async {
        await run {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw WallpaperScreenshotError.unreadable }
            let found = try await Task.detached(priority: .userInitiated) { try WallpaperScreenshot.positions(in: data) }.value
            try store.replaceSlots(with: found.slots)
            return found.known
                ? "No markers found, so Orbit used the known layout of this iPhone: \(found.slots.count) positions. Now choose the wallpaper screenshot."
                : "Found \(found.slots.count) positions. Now choose the wallpaper screenshot."
        }
    }

    private func cropWallpaper(_ item: PhotosPickerItem, dark: Bool) async {
        let slots = saved.slots
        await run {
            guard !slots.isEmpty else { throw WallpaperScreenshotError.noPositions }
            guard let data = try await item.loadTransferable(type: Data.self) else { throw WallpaperScreenshotError.unreadable }
            let crops = try await Task.detached(priority: .userInitiated) { try WallpaperScreenshot.crops(of: data, slots: slots) }.value
            guard !crops.isEmpty else { throw WallpaperScreenshotError.otherScreen }
            for (id, png) in crops {
                try store.saveCrop(png, slot: id, dark: dark)
            }
            return "Cropped the wallpaper for \(crops.count) positions. Choose each widget's Position in Edit Widget."
        }
    }

    private func reset() {
        do {
            try store.reset()
        } catch {
            result = error.localizedDescription
        }
        saved = store.load()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func run(_ work: () async throws -> String) async {
        working = true
        defer { working = false }
        do {
            result = try await work()
        } catch {
            result = error.localizedDescription
        }
        saved = store.load()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

enum WallpaperScreenshotError: LocalizedError {
    case unreadable, noMarkers, noPositions, otherScreen

    var errorDescription: String? {
        switch self {
        case .unreadable: "Orbit can't read this image."
        case .noMarkers: "No markers found. Turn on Show markers, check that the widgets show colored markers, and take the screenshot again."
        case .noPositions: "Calibrate the positions first."
        case .otherScreen: "This screenshot doesn't match a calibrated screen. Take it on the same display and in the same orientation as the markers."
        }
    }
}

enum WallpaperScreenshot {
    struct Positions: Sendable {
        var slots: [WallpaperSlot]
        /// From the known layout of the screen instead of markers.
        var known: Bool
    }

    static func positions(in data: Data) throws -> Positions {
        let image = try image(data)
        let screen = PixelSize(width: image.width, height: image.height)
        let slots = try WallpaperCalibration.slots(for: WallpaperCalibration.markers(in: pixels(image)), screen: screen)
        if !slots.isEmpty { return Positions(slots: slots, known: false) }
        if let known = WallpaperCalibration.knownSlots(screen: screen) { return Positions(slots: known, known: true) }
        throw WallpaperScreenshotError.noMarkers
    }

    /// PNG crops of the wallpaper screenshot for the slots of its screen, by slot id.
    static func crops(of data: Data, slots: [WallpaperSlot]) throws -> [(String, Data)] {
        let image = try image(data)
        let size = PixelSize(width: image.width, height: image.height)
        return slots.compactMap { slot in
            guard let rect = WallpaperCalibration.cropRect(slot.rect, screen: slot.screen, wallpaper: size),
                  let cropped = image.cropping(to: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)),
                  let png = png(cropped) else { return nil }
            return (slot.id, png)
        }
    }

    private static func image(_ data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw WallpaperScreenshotError.unreadable }
        return image
    }

    /// The screenshot as sRGB, where the markers have the colors the widgets drew.
    private static func pixels(_ image: CGImage) throws -> PixelBuffer {
        let width = image.width, height = image.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw WallpaperScreenshotError.unreadable }
        return PixelBuffer(width: width, height: height, rgba: rgba)
    }

    private static func png(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
