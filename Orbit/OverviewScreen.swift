import SwiftUI

struct OverviewScreen: View {
    let apps: [MiniAppManifest]
    let snapshot: DataSnapshot
    let statuses: [SetupArea: SetupStatus]
    let open: (OrbitDestination) -> Void

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            List {
                VStack(alignment: .leading, spacing: 4) {
                    Text(timeline.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(Greeting.text(at: timeline.date))
                        .font(.largeTitle.bold())
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))

                Section("Mini-Apps") {
                    ForEach(apps) { app in
                        Button {
                            open(.miniApp(app.id))
                        } label: {
                            MiniAppTile(app: app, context: DataContext(snapshot: snapshot, date: timeline.date))
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                    }
                    if apps.isEmpty {
                        Text("Keine Mini-Apps")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Einrichtung") {
                    ForEach(SetupArea.allCases) { area in
                        if let status = statuses[area] {
                            Button {
                                open(.setup(area))
                            } label: {
                                HStack {
                                    SetupRow(area: area, status: status)
                                    Image(systemName: "chevron.forward")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Übersicht")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MiniAppTile: View {
    let app: MiniAppManifest
    let context: DataContext

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(app.name, systemImage: app.symbol)
                .font(.headline)
                .foregroundStyle(app.tintColor)
            MiniAppWidgetContent(manifest: app, family: .systemMedium, context: context)
                .frame(maxWidth: .infinity, minHeight: 138, maxHeight: 138)
        }
        .padding(16)
        .background { MiniAppWidgetBackground(tint: app.tintColor) }
        .contentShape(.rect)
    }
}
