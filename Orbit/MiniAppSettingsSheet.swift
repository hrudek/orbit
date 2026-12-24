import SwiftUI

/// The settings of one app, opened from its screen. Another setting is another section here.
struct MiniAppSettingsSheet: View {
    let app: MiniAppManifest
    let settings: MiniAppSettings
    let save: (MiniAppSettings) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if app.readsCalendar {
                    CalendarSettingsSection(calendarIDs: settings.calendarIDs) { ids in
                        var changed = settings
                        changed.calendarIDs = ids
                        save(changed)
                    }
                }
            }
            .navigationTitle("Settings: \(app.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}

private struct CalendarSettingsSection: View {
    let calendarIDs: [String]?
    let save: ([String]?) -> Void
    @State private var choices: [CalendarChoice] = []

    private var picked: Set<String> { Set(calendarIDs ?? []) }

    var body: some View {
        Section {
            if EventKitReader.calendarAccess == .granted {
                let titles = CalendarChoice.titles(of: choices)
                row("All Calendars", selected: picked.isEmpty) { save(nil) }
                ForEach(choices, id: \.id) { choice in
                    row(titles[choice.id] ?? choice.name, selected: picked.contains(choice.id)) { toggle(choice.id) }
                }
            } else {
                Text("Orbit has no access to your calendars. Allow it in Orbit's settings under Permissions.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Calendars")
        } footer: {
            Text("The app and its widgets show events only from these calendars.")
        }
        .task { choices = EventKitReader().calendarChoices() }
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggle(_ id: String) {
        let ids = picked.symmetricDifference([id])
        save(choices.map(\.id).filter(ids.contains))
    }
}
