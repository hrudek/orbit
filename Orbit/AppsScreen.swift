import SwiftUI

struct LauncherActions {
    let launch: (LauncherApp) -> Void
    let isPinned: (PinRef) -> Bool
    let togglePin: (PinRef) -> Void
    let canEdit: (LauncherApp) -> Bool
    let edit: (LauncherApp) -> Void
    let delete: (LauncherApp) -> Void
    let showVersions: (MiniAppManifest) -> Void
    let showWidgets: (MiniAppManifest) -> Void
}

struct AppsScreen: View {
    let apps: [LauncherApp]
    let page: PageActions
    let launcher: LauncherActions
    @AppStorage("OrbitAppsLayout") private var chosenLayout = GalleryLayout.grid
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: GalleryLayout { typeSize.isAccessibilitySize ? .list : chosenLayout }

    var body: some View {
        let sections = LauncherSections(apps)
        OrbitPage(title: "Apps", actions: page) {
            LayoutMenu(layout: $chosenLayout) {}
        } content: {
            if apps.isEmpty {
                GalleryMessage(title: "No apps yet", symbol: "sparkles", text: "Describe an app and Orbit builds it.") {
                    Button("New App", action: page.newApp)
                }
            }
            grid(sections.apps)
            if !sections.widgets.isEmpty {
                GallerySection(title: "Only Widgets") { grid(sections.widgets) }
            }
        }
        .animation(OrbitMotion.animation(reduceMotion: reduceMotion), value: chosenLayout)
    }

    private func grid(_ apps: [LauncherApp]) -> some View {
        GalleryGrid(layout: layout) {
            ForEach(apps) { LauncherTile(app: $0, layout: layout, actions: launcher) }
        }
    }
}

struct LauncherTile: View {
    let app: LauncherApp
    let layout: GalleryLayout
    let actions: LauncherActions

    var body: some View {
        GalleryTile(title: app.name, line: app.line(in: layout), symbol: app.lineSymbol, spokenTitle: app.accessibilityName,
                    zoomID: app.ref.description, layout: layout, action: { actions.launch(app) }) { height in
            OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: min(height * 0.8, 112), artwork: app.artwork)
                .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        } items: {
            LauncherMenuItems(app: app, actions: actions)
        }
    }
}

struct LauncherMenuItems: View {
    let app: LauncherApp
    let actions: LauncherActions

    var body: some View {
        switch app {
        case .miniApp(let manifest):
            if actions.canEdit(app) {
                Button("Edit with AI", systemImage: "sparkles") { actions.edit(app) }
            }
            if !app.isWidgetOnly { PinMenuItems(app: app, pinned: actions.isPinned(app.ref)) { actions.togglePin(app.ref) } }
            if !manifest.widgets.families.isEmpty {
                Button("Widgets", systemImage: "square.grid.2x2") { actions.showWidgets(manifest) }
            }
            Button("Versions", systemImage: "clock.arrow.circlepath") { actions.showVersions(manifest) }
            Button("Delete", systemImage: "trash", role: .destructive) { actions.delete(app) }
        case .shortcut:
            Button("Edit Shortcut", systemImage: "pencil") { actions.edit(app) }
            PinMenuItems(app: app, pinned: actions.isPinned(app.ref)) { actions.togglePin(app.ref) }
            Button("Delete Shortcut", systemImage: "trash", role: .destructive) { actions.delete(app) }
        }
    }
}

private extension LauncherApp {
    func line(in layout: GalleryLayout) -> String {
        switch self {
        case .miniApp(let app): (layout == .grid ? nil : app.summary) ?? (app.isWidgetOnly ? "Widget" : "App")
        case .shortcut(let shortcut):
            switch shortcut.target {
            case .url: "Shortcut"
            case .shortcut: "Apple Shortcut"
            }
        }
    }

    var lineSymbol: String {
        badge?.symbol ?? (isWidgetOnly ? "square.grid.2x2" : "circle.hexagongrid")
    }
}
