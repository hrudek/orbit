import SwiftUI

struct FleetEntryTile: View {
    let entry: FleetEntry
    let model: FleetModel
    let now: Date
    let layout: GalleryLayout
    let open: () -> Void

    var body: some View {
        switch entry {
        case .machine(let machine):
            FleetTile(machine: machine, status: FleetStatus(machine, stale: model.isStale(at: now), now: now), layout: layout,
                      open: open, refresh: refresh)
        case .network(let network):
            NetworkTile(network: network, status: FleetStatus(network, freshness: model.freshness(of: network, at: now), now: now),
                        layout: layout, open: open, refresh: refresh)
        }
    }

    private func refresh() {
        Task { await model.load() }
    }
}

private struct NetworkTile: View {
    let network: FleetNetwork
    let status: FleetStatus
    let layout: GalleryLayout
    let open: () -> Void
    let refresh: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        GalleryTile(title: "Network", line: status.line, symbol: status.symbol, symbolColor: status.level.problemColor(theme),
                    status: status.level.dot(theme), spokenTitle: "Network, \(status.level.title)",
                    zoomID: OrbitZoom.fleet(.network), readings: readings, layout: layout, action: open) { _ in
            DevicePicture(kind: .gateway, stale: status.level == .stale)
        } items: {
            Button("Details", systemImage: "info.circle", action: open)
            Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
        }
    }

    private var readings: [Reading] {
        [("Devices", network.onlineDevices), ("Clients", network.clients?.total?.formatted()), ("Latency", network.latency())]
            .compactMap { title, value in value.map { Reading(title: title, value: $0) } }
    }
}

struct FleetNetworkSheet: View {
    let model: FleetModel

    var body: some View {
        OrbitSheet(title: "Network", tint: FleetMachine.Kind.gateway.tint, detents: [.fraction(0.8), .large]) {
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                if let network = model.fleet?.network {
                    let now = max(timeline.date, .now)
                    FleetDetailScroll(model: model) {
                        NetworkDetail(network: network, freshness: model.freshness(of: network, at: now), now: now)
                    }
                } else {
                    ContentUnavailableView("Network not available", systemImage: "network",
                                           description: Text("The last report no longer lists it."))
                }
            }
            .toolbar(removing: .title)
        }
    }
}

private struct NetworkDetail: View {
    let network: FleetNetwork
    let freshness: FleetNetwork.Freshness
    let now: Date
    @Environment(\.orbitTheme) private var theme

    private var stale: Bool { freshness != .current }

    var body: some View {
        let status = FleetStatus(network, freshness: freshness, now: now)
        let details = FleetNetworkDetails(network, stale: stale)
        VStack(spacing: OrbitSpacing.m) {
            FleetHeader(title: "Network", line: line(status), picture: DevicePicture(kind: .gateway, stale: stale))
            if stale {
                FleetSection {
                    if freshness == .unavailable {
                        FleetNote(text: "\(status.line) · last checked \(FleetFormat.time(network.checked, now: now))", symbol: "clock.badge.exclamationmark", color: theme.warning)
                    }
                    FleetNote(text: "Last known values, not the current state.",
                              symbol: freshness == .unavailable ? "info.circle" : "clock.badge.exclamationmark",
                              color: freshness == .unavailable ? theme.secondary : theme.warning)
                }
            }
            FleetIssues(issues: network.problems, stale: stale)
            FleetRows(rows: details.totals, title: stale ? "Last known status" : nil, stale: stale)
            ForEach(details.groups) { FleetRows(rows: $0.rows, title: $0.title, stale: stale) }
            FleetLastCheck(checked: network.checked, now: now)
        }
    }

    private func line(_ status: FleetStatus) -> String {
        guard !stale, let devices = network.onlineDevices else { return status.level.title }
        return [status.level == .online ? nil : status.level.title, "\(devices) devices online"].compactMap(\.self).joined(separator: " · ")
    }
}
