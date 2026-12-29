import Foundation
import SwiftUI
import Testing
import UIKit
import WidgetKit

/// Renders each manifest's widget families with the app's own renderer to PNG, with the sample data in
/// docs/fixtures/sample-data.json. Run by scripts/local-widget-renders.sh, which passes `ORBIT_RENDER_INPUT`,
/// `ORBIT_RENDER_OUTPUT` and `ORBIT_RENDER_REPO` (the Linux simulator sees the repository at another path).
@MainActor
struct WidgetRenderTests {
    static let repo = ProcessInfo.processInfo.environment["ORBIT_RENDER_REPO"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    @Test func renderManifests() throws {
        let environment = ProcessInfo.processInfo.environment
        let input = URL(fileURLWithPath: environment["ORBIT_RENDER_INPUT"] ?? "docs/examples", relativeTo: Self.repo)
        let output = URL(fileURLWithPath: try #require(environment["ORBIT_RENDER_OUTPUT"], "ORBIT_RENDER_OUTPUT is not set"))
        let (fixture, scene) = try Self.setup()
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let files = try FileManager.default.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try #require(!files.isEmpty, "No manifests in \(input.path)")

        let (outputs, duplicates) = Self.outputs(for: files)
        for name in duplicates { Issue.record("Two manifests would both write \(name)-*.png") }
        var rows: [ContactSheet.Row] = []
        for (file, name) in outputs {
            let manifest: MiniAppManifest
            do {
                manifest = try MiniAppManifest.decode(Data(contentsOf: file))
            } catch {
                Issue.record("\(file.lastPathComponent) is no manifest: \(error)")
                continue
            }
            let context = try fixture.context(for: manifest)
            var images: [UIImage] = []
            for family in MiniAppWidgetFamily.allCases {
                print("Rendering \(name) \(family.rawValue)")
                let image = try composite(manifest, family: family, context: context, fixture: fixture, in: scene)
                #expect(image.drewContent, "\(name) \(family.rawValue) drew only its background")
                if let fullColor = image.fullColor {
                    try write(fullColor, to: output.appending(path: "\(name)-\(family.rawValue)-fullColor.png"))
                }
                try write(image.final, to: output.appending(path: "\(name)-\(family.rawValue).png"))
                images.append(image.final)
            }
            rows.append(ContactSheet.Row(name: name, images: images))
        }

        // One sheet for all manifests outgrew what the PNG encoder writes (11 rows of 16-bit pixels at 2x are about
        // 250 MB), so each sheet holds a few.
        for (index, start) in stride(from: 0, to: rows.count, by: Self.rowsPerSheet).enumerated() {
            let sheet = ImageRenderer(content: ContactSheet(rows: Array(rows[start..<min(start + Self.rowsPerSheet, rows.count)])))
            sheet.scale = 2
            let file = index == 0 ? "contact-sheet.png" : "contact-sheet-\(index + 1).png"
            print("Rendering \(file)")
            try write(try #require(sheet.uiImage, "\(file) did not render"), to: output.appending(path: file))
        }
    }

    static let rowsPerSheet = 3

    /// Output names without `.miniapp.json` or `.json`, and the names that more than one file would use.
    static func outputs(for files: [URL]) -> (outputs: [(file: URL, name: String)], duplicates: [String]) {
        var seen = Set<String>(), duplicates: [String] = []
        var outputs: [(file: URL, name: String)] = []
        for file in files {
            let last = file.lastPathComponent
            let suffix = last.hasSuffix(".miniapp.json") ? ".miniapp.json" : last.hasSuffix(".json") ? ".json" : ""
            let name = String(last.dropLast(suffix.count))
            if seen.insert(name.lowercased()).inserted { outputs.append((file, name)) } else { duplicates.append(name) }
        }
        return (outputs, duplicates)
    }

    /// The PNG as written (Lock Screen families composited on the backdrop, vibrant), its full-color variant, and
    /// whether it differs from the same composite without content.
    private func composite(_ manifest: MiniAppManifest, family: MiniAppWidgetFamily, context: DataContext,
                           fixture: SampleFixture, in scene: UIWindowScene) throws -> (final: UIImage, fullColor: UIImage?, drewContent: Bool) {
        let size = try fixture.family(family)
        let frame = CGSize(width: size.width, height: size.height)
        let drawn = render(RenderedWidget(manifest: manifest, family: family, context: context, fixture: fixture, size: size),
                           size: frame, scale: fixture.scale, in: scene)
        let backgroundOnly = render(RenderedWidget(manifest: manifest, family: family, context: context, fixture: fixture,
                                                   size: size, showsContent: false),
                                    size: frame, scale: fixture.scale, in: scene)
        guard family.isAccessory else { return (drawn, nil, drawn.rgba() != backgroundOnly.rgba()) }
        let backdrop = UIColor(fixture.lockScreenBackground.color(tint: manifest.tintColor))
        let final = drawn.lockScreen(on: backdrop, vibrant: true)
        return (final, drawn.lockScreen(on: backdrop, vibrant: false),
                final.rgba() != backgroundOnly.lockScreen(on: backdrop, vibrant: true).rgba())
    }

    /// Black text is invisible in the vibrant Lock Screen look, so the composite counts as blank.
    @Test func blankCheckComparesTheCompositedImage() throws {
        let (fixture, scene) = try Self.setup()
        let manifest = try Self.manifest(widgets: ##"{"accessoryRectangular": {"type": "text", "text": "Hidden", "color": "#000000"}}"##)
        let image = try composite(manifest, family: .accessoryRectangular, context: try fixture.context(for: manifest),
                                  fixture: fixture, in: scene)
        #expect(!image.drewContent)
    }

    /// The circular accessory is a circle: a full-frame fill leaves the corners to the backdrop.
    @Test func circularAccessoryClipsToACircle() throws {
        let (fixture, scene) = try Self.setup()
        let manifest = try Self.manifest(widgets: ##"{"accessoryCircular": {"type": "shape", "shape": "rectangle", "fill": "#FFFFFF"}}"##)
        let image = try composite(manifest, family: .accessoryCircular, context: try fixture.context(for: manifest),
                                  fixture: fixture, in: scene).final
        let bytes = image.rgba(), width = image.cgImage!.width, center = (width / 2 * width + width / 2) * 4
        #expect(bytes[0] == 0 && bytes[center] == 255, "corner \(bytes[0]), center \(bytes[center])")
    }

    /// The shared layout cases as drawn: every segment within a pixel of its place, the gaps transparent.
    @Test func segmentedBarDrawsTheSharedLayout() throws {
        struct Index: Decodable {
            struct Case: Decodable {
                var note: String
                var values: [Double?]
                var width: Double
                var spacing: Double?
                var minLength: Double?
                var pieces: [[Double]]
            }
            var cases: [Case]
        }
        let (fixture, scene) = try Self.setup()
        let context = try fixture.context(for: try Self.manifest(widgets: "{}"))
        let url = Self.repo.appending(path: "docs/fixtures/segmented-bar-layout.json")
        for layout in try JSONDecoder().decode(Index.self, from: Data(contentsOf: url)).cases where layout.width > 0 {
            let bar = MiniAppNode(content: .segmentedBar(.init(
                segments: layout.values.map { .init(value: $0.map(MiniAppOperand.constant) ?? .binding("missing"), color: .named(.white)) },
                height: 12, spacing: layout.spacing, cornerRadius: 0, minLength: layout.minLength)))
            let image = render(MiniAppView(node: bar, context: context, tint: .blue), size: CGSize(width: layout.width, height: 12), scale: 3, in: scene)
            let bytes = image.rgba(), width = image.cgImage!.width, row = width * (image.cgImage!.height / 2)
            for column in 0..<width {
                let from = Double(column) / 3, to = Double(column + 1) / 3
                let covered = layout.pieces.reduce(0) { $0 + max(0, min(to, $1[1] + $1[2]) - max(from, $1[1])) * 3 }
                let alpha = Double(bytes[(row + column) * 4 + 3]) / 255
                #expect(abs(alpha - covered) < 0.05, "\(layout.note): \(alpha) instead of \(covered) at \(from) pt")
            }
        }
    }

    /// The tinted and clear styles replace the colors, so each segment draws with its own opacity.
    @Test func segmentedBarKeepsItsSegmentsApartWithoutColors() throws {
        let (fixture, scene) = try Self.setup()
        let node = try JSONDecoder().decode(MiniAppNode.self, from: Data("""
        {"type": "segmentedBar", "height": 12, "spacing": 0, "segments": [{"value": 1, "color": "red"}, {"value": 1, "color": "blue"}, {"value": 1, "color": "green"}]}
        """.utf8))
        let context = try fixture.context(for: try Self.manifest(widgets: "{}"))
        let image = render(MiniAppView(node: node, context: context, tint: .blue).environment(\.widgetRenderingMode, .accented),
                           size: CGSize(width: 90, height: 12), scale: 3, in: scene)
        let bytes = image.rgba(), width = image.cgImage!.width, row = width * (image.cgImage!.height / 2)
        let alphas = [1, 3, 5].map { Double(bytes[(row + width * $0 / 6) * 4 + 3]) / 255 }
        #expect(zip(alphas, [1, 0.65, 0.3]).allSatisfy { abs($0 - $1) < 0.02 }, "\(alphas)")
    }

    @Test func duplicateOutputNamesAreReported() {
        let files = ["a.json", "b.miniapp.json", "a.miniapp.json", "foo.json.backup.json", "foo.backup.json", "B.json"]
            .map { URL(fileURLWithPath: "/tmp/\($0)") }
        let (outputs, duplicates) = Self.outputs(for: files)
        #expect(outputs.map { $0.name } == ["a", "b", "foo.json.backup", "foo.backup"])
        #expect(duplicates == ["a", "B"])
    }

    private static func setup() throws -> (SampleFixture, UIWindowScene) {
        let fixture = try SampleFixture.load(repo.appending(path: "docs/fixtures/sample-data.json"))
        let scene = try #require(UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first,
                                 "The host app has no window scene")
        return (fixture, scene)
    }

    private static func manifest(widgets: String) throws -> MiniAppManifest {
        let json = #"{"formatVersion": 1, "id": "probe", "name": "Probe", "symbol": "ruler", "tint": "blue", "version": 1, "#
            + #""summary": "Render test.", "dataBindings": [], "layout": {"type": "text", "text": "Probe"}, "widgets": "#
            + widgets + "}"
        return try MiniAppManifest.decode(Data(json.utf8))
    }

    /// Draws through a window like the system does, so UIKit-backed views (progress bars, toggles) appear,
    /// which `ImageRenderer` replaces with a placeholder.
    private func render(_ view: some View, size: CGSize, scale: CGFloat, in scene: UIWindowScene) -> UIImage {
        let host = UIHostingController(rootView: view)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        return image
    }

    private func write(_ image: UIImage, to url: URL) throws {
        let data = try #require(image.pngData(), "\(url.lastPathComponent): no PNG data for a \(image.size.width)×\(image.size.height) image at scale \(image.scale)")
        try data.write(to: url)
    }
}

struct SampleFixture: Decodable {
    struct Family: Decodable {
        var width: Double
        var height: Double
        var margin: Double
        var cornerRadius: Double
    }

    struct Defaults: Decodable {
        var text: String
        var symbolName: String
        var date: Date
        var number: [String: Double]
    }

    struct Missing: Error, CustomStringConvertible {
        var description: String
    }

    var now: Date
    var timeZone: String
    var locale: String
    var colorScheme: String
    var scale: Double
    var families: [String: Family]
    var lockScreenBackground: MiniAppColor
    var defaults: Defaults
    var values: [String: DataValue]

    static func load(_ url: URL) throws -> SampleFixture {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SampleFixture.self, from: Data(contentsOf: url))
    }

    func family(_ family: MiniAppWidgetFamily) throws -> Family {
        guard let size = families[family.rawValue] else { throw Missing(description: "sample-data.json has no size for \(family.rawValue)") }
        return size
    }

    func context(for manifest: MiniAppManifest) throws -> DataContext {
        var points = values.mapValues { DataPoint($0, updatedAt: now) }
        for key in manifest.dataBindings where points[key] == nil {
            if let value = try sampleValue(for: key) {
                points[key] = DataPoint(value, updatedAt: now)
            }
        }
        guard let zone = TimeZone(identifier: timeZone) else { throw Missing(description: "Unknown time zone \(timeZone)") }
        let snapshot = DataSnapshot(points: points).with(state: MiniAppStateRecord(), specs: manifest.state, now: now)
        return DataContext(snapshot: snapshot, date: now, locale: Locale(identifier: locale), timeZone: zone)
    }

    private func sampleValue(for key: String) throws -> DataValue? {
        guard let binding = DataCatalog.binding(for: key) else { return nil }
        switch binding.kind {
        case .number:
            let display = binding.display?.rawValue ?? "plain"
            guard let number = defaults.number[display] else {
                throw Missing(description: "sample-data.json has no default number for display \(display) (\(key))")
            }
            return .number(number)
        case .date: return .date(defaults.date)
        case .text: return .text(binding.isSymbolName ? defaults.symbolName : defaults.text)
        }
    }
}

/// The widget as the extension draws it (OrbitWidgets/MiniAppWidget.swift): content inside the system content
/// margins on the container background, which the Lock Screen families do not have.
struct RenderedWidget: View {
    let manifest: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext
    let fixture: SampleFixture
    let size: SampleFixture.Family
    var showsContent = true

    var body: some View {
        MiniAppWidgetContent(manifest: manifest, family: family, context: context)
            .environment(\.miniAppIsWidget, true)
            .opacity(showsContent ? 1 : 0)
            .padding(size.margin)
            .frame(width: size.width, height: size.height)
            .background {
                if !family.isAccessory {
                    MiniAppWidgetBackground(tint: manifest.tintColor, fill: manifest.widgets.background)
                }
            }
            .clipShape(family == .accessoryCircular ? AnyShape(Circle())
                       : AnyShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)))
            .environment(\.colorScheme, family.isAccessory || fixture.colorScheme == "dark" ? .dark : .light)
            .environment(\.locale, Locale(identifier: fixture.locale))
            .environment(\.timeZone, context.timeZone)
    }
}

extension UIImage {
    /// The Lock Screen look on `backdrop`. Vibrant: each pixel's luminance becomes the opacity of white, as the
    /// system's vibrant rendering mode draws accessory widgets; otherwise the colors as drawn.
    func lockScreen(on backdrop: UIColor, vibrant: Bool) -> UIImage {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        backdrop.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let back = [red, green, blue].map { Double($0) * 255 }
        var bytes = rgba()
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let color = (0..<3).map { Double(bytes[index + $0]) }
            let coverage = Double(bytes[index + 3]) / 255
            let white = (0.2126 * color[0] + 0.7152 * color[1] + 0.0722 * color[2]) / 255
            for channel in 0..<3 {
                let value = vibrant
                    ? back[channel] * (1 - white) + 255 * white
                    : back[channel] * (1 - coverage) + color[channel]
                bytes[index + channel] = UInt8(min(max(value.rounded(), 0), 255))
            }
            bytes[index + 3] = 255
        }
        return UIImage(rgba: bytes, width: cgImage!.width, height: cgImage!.height, scale: scale)
    }

    /// Premultiplied RGBA bytes.
    func rgba() -> [UInt8] {
        let image = cgImage!
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            Self.context(buffer.baseAddress, width: image.width, height: image.height)
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    private convenience init(rgba bytes: [UInt8], width: Int, height: Int, scale: CGFloat) {
        var bytes = bytes
        let image = bytes.withUnsafeMutableBytes { Self.context($0.baseAddress, width: width, height: height).makeImage()! }
        self.init(cgImage: image, scale: scale, orientation: .up)
    }

    private static func context(_ data: UnsafeMutableRawPointer?, width: Int, height: Int) -> CGContext {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
}

struct ContactSheet: View {
    struct Row {
        var name: String
        var images: [UIImage]
    }

    let rows: [Row]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 24) {
            GridRow {
                Text("")
                ForEach(MiniAppWidgetFamily.allCases, id: \.self) { Text($0.rawValue).font(.caption.bold()) }
            }
            ForEach(rows, id: \.name) { row in
                GridRow {
                    Text(row.name).font(.headline)
                    ForEach(row.images.indices, id: \.self) { index in
                        Image(uiImage: row.images[index])
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .background(Color(white: 0.35))
    }
}
