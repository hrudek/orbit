import Foundation
import SwiftUI
import Testing
import UIKit

/// Renders each manifest's widget families with the app's own renderer to PNG, with the sample data in
/// docs/fixtures/sample-data.json. Run by .github/orbit/widget-renders.sh, which passes the paths through
/// `TEST_RUNNER_ORBIT_RENDER_INPUT` and `TEST_RUNNER_ORBIT_RENDER_OUTPUT`.
@MainActor
struct WidgetRenderTests {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    @Test func renderManifests() throws {
        let environment = ProcessInfo.processInfo.environment
        let input = URL(fileURLWithPath: environment["ORBIT_RENDER_INPUT"] ?? "docs/examples", relativeTo: Self.repo)
        let output = URL(fileURLWithPath: try #require(environment["ORBIT_RENDER_OUTPUT"], "ORBIT_RENDER_OUTPUT is not set"))
        let fixture = try SampleFixture.load(Self.repo.appending(path: "docs/fixtures/sample-data.json"))
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let files = try FileManager.default.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try #require(!files.isEmpty, "No manifests in \(input.path)")

        var rows: [ContactSheet.Row] = []
        for file in files {
            let name = file.lastPathComponent.replacingOccurrences(of: ".miniapp.json", with: "")
                .replacingOccurrences(of: ".json", with: "")
            let manifest: MiniAppManifest
            do {
                manifest = try MiniAppManifest.decode(Data(contentsOf: file))
            } catch {
                Issue.record("\(file.lastPathComponent) is no manifest: \(error)")
                continue
            }
            let context = fixture.context(for: manifest)
            var images: [UIImage] = []
            for family in MiniAppWidgetFamily.allCases {
                let view = RenderedWidget(manifest: manifest, family: family, context: context, fixture: fixture)
                let renderer = ImageRenderer(content: view)
                renderer.scale = fixture.scale
                let image = try #require(renderer.uiImage, "\(name) \(family.rawValue) did not render")
                try #require(image.pngData()).write(to: output.appending(path: "\(name)-\(family.rawValue).png"))
                images.append(image)
            }
            rows.append(ContactSheet.Row(name: name, images: images))
        }

        let sheet = ImageRenderer(content: ContactSheet(rows: rows))
        sheet.scale = 2
        try #require(sheet.uiImage?.pngData()).write(to: output.appending(path: "contact-sheet.png"))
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

    func family(_ family: MiniAppWidgetFamily) -> Family {
        families[family.rawValue]!
    }

    func context(for manifest: MiniAppManifest) -> DataContext {
        var points = values.mapValues { DataPoint($0, updatedAt: now) }
        for key in manifest.dataBindings where points[key] == nil {
            if let value = sampleValue(for: key) {
                points[key] = DataPoint(value, updatedAt: now)
            }
        }
        return DataContext(snapshot: DataSnapshot(points: points), date: now, locale: Locale(identifier: locale),
                           timeZone: TimeZone(identifier: timeZone)!)
    }

    private func sampleValue(for key: String) -> DataValue? {
        guard let binding = DataCatalog.binding(for: key) else { return nil }
        switch binding.kind {
        case .number: return .number(defaults.number[binding.display?.rawValue ?? "plain"]!)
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

    var body: some View {
        let size = fixture.family(family)
        MiniAppWidgetContent(manifest: manifest, family: family, context: context)
            .padding(size.margin)
            .frame(width: size.width, height: size.height)
            .background {
                if family.isAccessory {
                    fixture.lockScreenBackground.color(tint: manifest.tintColor)
                } else {
                    MiniAppWidgetBackground(tint: manifest.tintColor, fill: manifest.widgets.background)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .environment(\.colorScheme, family.isAccessory || fixture.colorScheme == "dark" ? .dark : .light)
            .environment(\.locale, Locale(identifier: fixture.locale))
            .environment(\.timeZone, context.timeZone)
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
