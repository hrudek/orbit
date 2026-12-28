import SwiftUI

struct SearchScreen: View {
    let model: OrbitModel
    let page: PageActions
    let launcher: LauncherActions
    let widgets: WidgetGalleryActions
    let openMachine: (FleetMachine) -> Void
    let build: (String) -> Void
    @State private var query = ""
    @Environment(\.orbitTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var layout: GalleryLayout { typeSize.isAccessibilitySize ? .list : .grid }
    private var searched: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var machines: [FleetMachine] { model.fleet.fleet?.ordered.filter { $0.matches(query) } ?? [] }
    private var apps: [LauncherApp] { LauncherSections(model.launcherApps, query: query).apps }
    private var matches: [MiniAppManifest] {
        model.miniApps.filter { !$0.widgets.families.isEmpty && LauncherApp.miniApp($0).matches(query) }
    }

    var body: some View {
        let machines = machines, apps = apps, matches = matches
        OrbitPage(title: "Search", actions: page) {} content: {
            field
            if machines.isEmpty && apps.isEmpty && matches.isEmpty {
                noMatch
            }
            if !machines.isEmpty {
                GallerySection(title: "Machines") {
                    TimelineView(.periodic(from: .now, by: 15)) { timeline in
                        let now = max(timeline.date, .now)
                        GalleryGrid(layout: layout) {
                            ForEach(machines) { machine in
                                FleetTile(machine: machine,
                                          status: FleetStatus(machine, stale: model.fleet.isStale(at: now), now: now),
                                          layout: layout, open: { openMachine(machine) },
                                          refresh: { Task { await model.fleet.load() } })
                            }
                        }
                    }
                }
            }
            if !apps.isEmpty {
                GallerySection(title: "Apps") {
                    GalleryGrid(layout: layout) {
                        ForEach(apps) { LauncherTile(app: $0, layout: layout, actions: launcher) }
                    }
                }
            }
            if !matches.isEmpty {
                GallerySection(title: "Widgets") {
                    // An app that is also a result above zooms from there.
                    WidgetCards(apps: matches, model: model, actions: widgets)
                        .environment(\.orbitZoom, nil)
                }
            }
        }
    }

    private var field: some View {
        HStack(spacing: OrbitSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.primary.opacity(0.85))
                .accessibilityHidden(true)
            TextField("Search", text: $query,
                      prompt: Text("Machines, apps, and widgets").foregroundStyle(theme.primary.opacity(0.75)))
                .foregroundStyle(theme.primary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(openOnlyMatch)
            if !query.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.primary.opacity(0.85))
                    .orbitHitTarget()
            }
        }
        .padding(.leading, OrbitSpacing.m)
        .padding(.trailing, query.isEmpty ? OrbitSpacing.m : OrbitSpacing.xxs)
        .frame(minHeight: 48)
        .frame(maxWidth: 660)
        .orbitGlass(.regular.interactive(), in: Capsule())
    }

    private func openOnlyMatch() {
        guard !searched.isEmpty else { return }
        let machines = machines, apps = apps
        // An app with a widget is listed twice but is one match.
        let others = matches.filter { app in !apps.contains { $0.ref == .miniApp(app.id) } }
        guard machines.count + apps.count + others.count == 1 else { return }
        machines.first.map(openMachine)
        apps.first.map(launcher.launch)
        others.first.map(widgets.open)
    }

    private var noMatch: some View {
        GalleryMessage(title: searched.isEmpty ? "Nothing here yet" : "No matches", symbol: "sparkles",
                       text: "Orbit can build an app or widget for it.") {
            if searched.isEmpty {
                Button("New App", action: page.newApp)
            } else {
                Button("Build “\(searched)”") { build(searched) }
            }
        }
    }
}
