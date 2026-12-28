import SwiftUI

struct LibraryScreen: View {
    let model: OrbitModel
    /// Whether the sheet of a machine is open.
    let machineOpen: Bool
    let page: PageActions
    let launcher: LauncherActions
    let openMachine: (FleetMachine) -> Void
    let connectExecutor: () -> Void
    @AppStorage("OrbitLibraryLayout") private var chosenLayout = GalleryLayout.grid
    @AppStorage("OrbitLibrarySort") private var sort = FleetSort.problems
    @State private var order: [FleetMachine.ID] = []
    @State private var scrolling = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: GalleryLayout { typeSize.isAccessibilitySize && chosenLayout != .live ? .list : chosenLayout }
    private var fleet: Fleet? { model.fleet.fleet }

    var body: some View {
        OrbitPage(title: "Library", actions: page) {
            LayoutMenu(layout: $chosenLayout, choices: GalleryLayout.allCases) {
                Picker("Sort Machines", selection: $sort) {
                    ForEach(FleetSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        } content: {
            if let fleet {
                machines(fleet)
            } else {
                noFleet
                if !model.pinnedApps.isEmpty {
                    GalleryGrid(layout: layout) { pinned }
                }
            }
        }
        .refreshable { await model.fleet.load() }
        .onScrollPhaseChange { _, phase in scrolling = phase.isScrolling }
        .animation(OrbitMotion.animation(reduceMotion: reduceMotion), value: chosenLayout)
        // Tiles do not move under a finger or behind a sheet.
        .onChange(of: scrolling || machineOpen ? nil : fleet?.ordered(by: sort).map(\.id), initial: true) { _, next in
            guard let next, next != order else { return }
            withAnimation(order.isEmpty ? nil : OrbitMotion.animation(reduceMotion: reduceMotion)) { order = next }
        }
    }

    private func machines(_ fleet: Fleet) -> some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            let now = max(timeline.date, .now)
            let stale = model.fleet.isStale(at: now)
            VStack(alignment: .leading, spacing: OrbitSpacing.s) {
                FleetNotice(fleet: fleet, stale: stale, now: now)
                GalleryGrid(layout: layout) {
                    ForEach(fleet.machines(in: order)) { machine in
                        FleetTile(machine: machine, status: FleetStatus(machine, stale: stale, now: now), layout: layout,
                                  open: { openMachine(machine) }, refresh: { Task { await model.fleet.load() } })
                    }
                    pinned
                }
            }
        }
    }

    private var pinned: some View {
        ForEach(model.pinnedApps) { LauncherTile(app: $0, layout: layout, actions: launcher) }
    }

    @ViewBuilder private var noFleet: some View {
        if model.executor.isConnected && !model.executor.needsSignIn {
            GalleryMessage(title: "No machines yet", symbol: "desktopcomputer",
                           text: "Your machines show here once the Orbit Fleet app in Executor reports them.") {
                Button("Check Again") { Task { await model.fleet.load() } }
            }
        } else {
            GalleryMessage(title: "Connect Executor", symbol: "arrow.triangle.2.circlepath",
                           text: "Orbit then shows your machines here and syncs your apps.") {
                Button("Connect", action: connectExecutor)
            }
        }
    }
}
