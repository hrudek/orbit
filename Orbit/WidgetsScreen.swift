import SwiftUI

struct WidgetGalleryActions {
    let open: (MiniAppManifest) -> Void
    let canEdit: (MiniAppManifest) -> Bool
    let edit: (MiniAppManifest) -> Void
    let showSizes: (MiniAppManifest) -> Void
    let showHowTo: () -> Void
    let delete: (MiniAppManifest) -> Void
}

/// The user's own widgets, drawn live.
struct WidgetsGalleryScreen: View {
    let model: OrbitModel
    let page: PageActions
    let actions: WidgetGalleryActions

    var body: some View {
        let apps = model.miniApps.filter { !$0.widgets.families.isEmpty }
        OrbitPage(title: "Widgets", actions: page) {} content: {
            if apps.isEmpty {
                GalleryMessage(title: "No widgets yet", symbol: "square.grid.2x2",
                               text: "Describe a widget and Orbit builds it for your Home Screen and Lock Screen.") {
                    Button("New Widget", action: page.newApp)
                }
            } else {
                WidgetCards(apps: apps, model: model, actions: actions)
            }
        }
    }
}

struct WidgetCards: View {
    let apps: [MiniAppManifest]
    let model: OrbitModel
    let actions: WidgetGalleryActions
    @State private var width: CGFloat = 0

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let sorted = apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            VStack(spacing: OrbitSpacing.m) {
                grid(sorted.filter { !$0.widgets.featured.isWide }, columns: max(2, Int(width / 178)), date: timeline.date)
                grid(sorted.filter(\.widgets.featured.isWide), columns: max(1, Int(width / 330)), date: timeline.date)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder private func grid(_ apps: [MiniAppManifest], columns: Int, date: Date) -> some View {
        if !apps.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: OrbitSpacing.s, alignment: .top), count: columns),
                      spacing: OrbitSpacing.m) {
                ForEach(apps) { app in
                    WidgetCard(app: app, context: DataContext(snapshot: model.actions.snapshot(model.snapshot, for: app), date: date),
                               actions: actions)
                }
            }
        }
    }
}

private struct WidgetCard: View {
    let app: MiniAppManifest
    let context: DataContext
    let actions: WidgetGalleryActions
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Button { actions.open(app) } label: { picture }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(app.name) widget")
                .accessibilityAddTraits(.isButton)
                .contentShape(.contextMenuPreview, .rect(cornerRadius: theme.tileRadius, style: .continuous))
                .contextMenu { items }
                .zoomSource(OrbitZoom.miniApp(app.id), radius: theme.tileRadius)
            HStack(spacing: 0) {
                Text(app.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                Spacer(minLength: OrbitSpacing.xxs)
                Menu { items } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.bold))
                        .foregroundStyle(theme.primary)
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More for \(app.name)")
            }
            .padding(.leading, OrbitSpacing.s)
            .frame(height: 34)
        }
    }

    @ViewBuilder private var picture: some View {
        let family = app.widgets.featured
        let canvas = family.isAccessory ? MiniAppWidgetFamily.systemSmall.previewSize : family.previewSize
        let widget = Color.clear
            .aspectRatio(canvas.width / canvas.height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    content(family, canvas: canvas)
                        .scaleEffect(proxy.size.width / canvas.width, anchor: .topLeading)
                }
            }
            .allowsHitTesting(false)
        let shape = RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous)
        if family.isAccessory || app.widgets.background == nil {
            widget
                .contentShape(shape)
                .orbitGlass(.regular.interactive(), in: shape)
        } else {
            widget
                .background { MiniAppWidgetBackground(tint: app.tintColor, fill: app.widgets.background) }
                .clipShape(shape)
                .contentShape(shape)
                .overlay { shape.strokeBorder(theme.glassEdge, lineWidth: 0.75).allowsHitTesting(false) }
        }
    }

    private func content(_ family: MiniAppWidgetFamily, canvas: CGSize) -> some View {
        MiniAppWidgetContent(manifest: app, family: family, context: context)
            .frame(width: family.isAccessory ? min(family.previewSize.width, canvas.width - 24) : nil,
                   height: family.isAccessory ? family.previewSize.height : nil)
            .padding(family.isAccessory ? 0 : 16)
            .frame(width: canvas.width, height: canvas.height)
    }

    @ViewBuilder private var items: some View {
        if actions.canEdit(app) {
            Button("Edit with AI", systemImage: "sparkles") { actions.edit(app) }
        }
        Button("All Sizes", systemImage: "square.grid.2x2") { actions.showSizes(app) }
        Button("How to Add to Home Screen", systemImage: "plus.app", action: actions.showHowTo)
        Button("Delete", systemImage: "trash", role: .destructive) { actions.delete(app) }
    }
}

private extension MiniAppWidgets {
    var featured: MiniAppWidgetFamily {
        let preferred: [MiniAppWidgetFamily] = [.systemMedium, .systemSmall, .systemLarge, .systemExtraLargePortrait,
                                                .accessoryRectangular, .accessoryCircular]
        return preferred.first { families.contains($0) } ?? .accessoryInline
    }
}

private extension MiniAppWidgetFamily {
    var isWide: Bool { !isAccessory && self != .systemSmall }
}
