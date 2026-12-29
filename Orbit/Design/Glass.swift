import SwiftUI

private struct OrbitGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let glass: Glass
    @Environment(\.orbitTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .glassEffect(glass, in: shape)
            .overlay {
                shape.strokeBorder(contrast == .increased ? theme.primary.opacity(0.7) : theme.glassEdge,
                                   lineWidth: contrast == .increased ? 1.5 : 0.75)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func orbitGlass(_ glass: Glass = .regular, in shape: some InsettableShape) -> some View {
        modifier(OrbitGlass(shape: shape, glass: glass))
    }

    func orbitGlass(_ glass: Glass = .regular, radius: CGFloat) -> some View {
        orbitGlass(glass, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Names the source of a zoom: every tab keeps its screens, so the same app can be on several of them at once.
struct OrbitZoom {
    struct Source: Hashable {
        let tab: OrbitTab
        let id: String
    }

    let namespace: Namespace.ID
    let tab: OrbitTab

    func source(_ id: String) -> Source { Source(tab: tab, id: id) }

    static func fleet(_ id: FleetEntry.ID) -> String {
        switch id {
        case .machine(let id): "machine:\(id)"
        case .network: "network"
        }
    }

    static func miniApp(_ id: String) -> String { PinRef.miniApp(id).description }
}

extension EnvironmentValues {
    @Entry var orbitZoom: OrbitZoom? = nil
}

private struct ZoomSource: ViewModifier {
    let id: String?
    let radius: CGFloat
    @Environment(\.orbitZoom) private var zoom

    func body(content: Content) -> some View {
        if let id, let zoom {
            content.matchedTransitionSource(id: zoom.source(id), in: zoom.namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        } else {
            content
        }
    }
}

extension View {
    func zoomSource(_ id: String?, radius: CGFloat) -> some View {
        modifier(ZoomSource(id: id, radius: radius))
    }
}

enum GalleryLayout: String, CaseIterable {
    case grid, large, list
    case live

    var title: String {
        switch self {
        case .grid: "Grid"
        case .large: "Large"
        case .list: "List"
        case .live: "Live"
        }
    }

    var symbol: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .large: "rectangle.grid.1x2"
        case .list: "list.bullet"
        case .live: "gauge.with.dots.needle.50percent"
        }
    }

    func columns(in width: CGFloat) -> Int {
        switch self {
        case .grid: max(2, Int(width / 178))
        case .large: max(1, Int(width / 300))
        case .list, .live: max(1, Int(width / 340))
        }
    }
}

struct GalleryGrid<Content: View>: View {
    let layout: GalleryLayout
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    private static var spacing: CGFloat { OrbitSpacing.s }

    var body: some View {
        // Less than the gap between the tiles, so their glass never flows together.
        GlassEffectContainer(spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .top),
                                     count: typeSize.isAccessibilitySize ? 1 : layout.columns(in: width)), spacing: Self.spacing) {
                content
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

struct Reading: Identifiable {
    let title: String
    let value: String

    var id: String { title }
}

struct GalleryTile<Picture: View, Items: View>: View {
    let title: String
    let line: String
    let symbol: String
    var symbolColor: Color?
    var status: Color?
    var dimmed = false
    var spokenTitle: String?
    var zoomID: String?
    var readings: [Reading] = []
    let layout: GalleryLayout
    let action: () -> Void
    @ViewBuilder let picture: (CGFloat) -> Picture
    @ViewBuilder let items: Items
    @Environment(\.orbitTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var lineSymbolWidth: CGFloat = 16

    var body: some View {
        Button(action: action) {
            Group {
                if isRow { row } else { card }
            }
            .contentShape(.rect(cornerRadius: theme.tileRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenTitle ?? title)
        .accessibilityValue(([line] + (layout == .live ? readings.map { "\($0.title) \($0.value)" } : [])).joined(separator: ", "))
        .orbitGlass(.regular.interactive(), radius: theme.tileRadius)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: theme.tileRadius, style: .continuous))
        .contextMenu { items }
        .zoomSource(zoomID, radius: theme.tileRadius)
        // Beside the context menu, not in it: a menu inside a view with a context menu opens, but its items do nothing.
        .overlay(alignment: isRow ? .topTrailing : .bottomTrailing) { menu }
    }

    private var menu: some View {
        Menu { items } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.bold))
                .foregroundStyle(theme.primary)
                .orbitHitTarget()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, OrbitSpacing.xxs)
        .padding(.vertical, isRow ? 11 : OrbitSpacing.xxs)
        .accessibilityLabel("More for \(title)")
    }

    private static var menuInset: CGFloat { 26 }

    private var isRow: Bool { layout == .list || layout == .live }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture(layout == .large ? 168 : 92)
                .frame(maxWidth: .infinity)
                .frame(height: layout == .large ? 168 : 92)
                .padding(.bottom, OrbitSpacing.s)
            texts(lineInset: Self.menuInset)
        }
        .padding(14)
        .overlay(alignment: .topLeading) { dot.padding(OrbitSpacing.s) }
    }

    private var row: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.s) {
            HStack(spacing: OrbitSpacing.s) {
                picture(46)
                    .frame(width: 62, height: 46)
                    .overlay(alignment: .topLeading) { dot.offset(x: -4, y: -4) }
                texts(lineInset: 0)
            }
            .padding(.trailing, Self.menuInset)
            if layout == .live && !readings.isEmpty {
                HStack(alignment: .top, spacing: OrbitSpacing.s) {
                    ForEach(readings, content: reading)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func reading(_ reading: Reading) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(reading.title)
                .font(.caption)
                .foregroundStyle(theme.primary.opacity(0.85))
            Text(reading.value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.primary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func texts(lineInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.primary)
                .opacity(dimmed ? 0.75 : 1)
            HStack(alignment: .firstTextBaseline, spacing: OrbitSpacing.xxs) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(symbolColor ?? theme.primary)
                    .frame(width: lineSymbolWidth)
                    .accessibilityHidden(true)
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(theme.primary.opacity(0.85))
            }
            .padding(.trailing, lineInset)
        }
        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var dot: some View {
        if let status {
            Circle()
                .fill(status)
                .frame(width: 9, height: 9)
                .padding(2)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 1.5)
                .accessibilityHidden(true)
        }
    }
}
