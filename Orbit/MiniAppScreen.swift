import SwiftUI
import UIKit

struct MiniAppScreen: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let healthNotice: HealthNotice?
    let isBuiltin: Bool
    let isModifiedBuiltin: Bool
    /// Who published it to Executor; nil when it only exists on this phone.
    let source: String?
    let hasConflict: Bool
    let canSendToT3: Bool
    let perform: (Action) -> Void

    enum Action {
        case showWidgets, edit, delete, restore, sendToT3, takeExecutorVersion, requestHealth, requestHealthRecords
    }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                if let healthNotice {
                    HealthNoticeView(notice: healthNotice, requestAccess: { perform(.requestHealth) },
                                     requestRecords: { perform(.requestHealthRecords) })
                        .padding()
                }
                MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: timeline.date), tint: app.tintColor)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                if hasConflict {
                    Label("Konflikt · lokal behalten", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding()
                } else if let source {
                    Label("Über Executor · \(source)", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding()
                }
            }
        }
        .navigationTitle(app.name)
        .toolbar {
            if !app.widgets.families.isEmpty {
                Button("Widgets", systemImage: "square.grid.2x2") { perform(.showWidgets) }
            }
            Menu("Mehr", systemImage: "ellipsis.circle") {
                Button("Mit KI ändern …", systemImage: "sparkles") { perform(.edit) }
                if hasConflict {
                    Button("Executor-Version übernehmen", systemImage: "arrow.down.circle") { perform(.takeExecutorVersion) }
                }
                if canSendToT3 {
                    Button("An T3 Code senden …", systemImage: "paperplane") { perform(.sendToT3) }
                }
                if isModifiedBuiltin {
                    Button("Original wiederherstellen", systemImage: "arrow.uturn.backward") { perform(.restore) }
                }
                if !isBuiltin {
                    Button("Löschen", systemImage: "trash", role: .destructive) { perform(.delete) }
                }
            }
        }
    }
}

struct WidgetGallery: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let context = DataContext(snapshot: snapshot, date: timeline.date)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), alignment: .top)], alignment: .leading, spacing: 28) {
                    ForEach(app.widgets.families, id: \.self) { family in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(family.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            WidgetFrame(app: app, family: family, context: context)
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Widgets: \(app.name)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WidgetFrame: View {
    let app: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext

    var body: some View {
        let size = family.previewSize
        if family.isAccessory {
            MiniAppWidgetContent(manifest: app, family: family, context: context)
                .frame(width: size.width, height: size.height)
                .padding(10)
                .background(Color.black.gradient, in: .rect(cornerRadius: 18))
                .environment(\.colorScheme, .dark)
        } else {
            MiniAppWidgetContent(manifest: app, family: family, context: context)
                .padding(16)
                .frame(width: size.width, height: size.height)
                .background { MiniAppWidgetBackground(tint: app.tintColor) }
                .clipShape(.rect(cornerRadius: 22))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }
}

private extension MiniAppWidgetFamily {
    var title: String {
        switch self {
        case .systemSmall: "Klein"
        case .systemMedium: "Mittel"
        case .systemLarge: "Groß"
        case .accessoryCircular: "Sperrbildschirm rund"
        case .accessoryRectangular: "Sperrbildschirm rechteckig"
        case .accessoryInline: "Sperrbildschirm Zeile"
        }
    }

    var previewSize: CGSize {
        switch self {
        case .systemSmall: CGSize(width: 170, height: 170)
        case .systemMedium: CGSize(width: 364, height: 170)
        case .systemLarge: CGSize(width: 364, height: 382)
        case .accessoryCircular: CGSize(width: 76, height: 76)
        case .accessoryRectangular: CGSize(width: 172, height: 76)
        case .accessoryInline: CGSize(width: 257, height: 26)
        }
    }
}

/// Asks for Health access, or says which Health data is missing.
private struct HealthNoticeView: View {
    let notice: HealthNotice
    let requestAccess: () -> Void
    let requestRecords: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch notice {
            case .request:
                Label("Diese Mini-App zeigt Health-Daten", systemImage: "heart.text.square")
                    .font(.headline)
                Text("Orbit fragt einmal nach allen Health-Daten. iOS zeigt dann ein eigenes Fenster: Tippe dort auf „Alle aktivieren“ und „Erlauben“.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Alle Health-Daten freigeben", systemImage: "checkmark.shield", action: requestAccess)
                    .buttonStyle(.borderedProminent)
            case .shareRecords(let records, let noData):
                Label(records.joined(separator: ", "), systemImage: "pills")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text("Medikamente und Brillenrezepte gibt iOS einzeln frei. Tippe auf „Medikamente & Sehhilfen freigeben“ und wähle in den Fenstern von iOS aus, was Orbit sehen darf. Ohne Freigabe bleiben diese Werte leer.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Medikamente & Sehhilfen freigeben", systemImage: "checkmark.shield", action: requestRecords)
                    .buttonStyle(.borderedProminent)
                if !noData.isEmpty {
                    settingsHint(noData)
                }
            case .noData(let texts):
                settingsHint(texts)
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 16))
        .frame(maxWidth: .infinity)
    }

    /// Sources without data that the Health settings switch on.
    @ViewBuilder
    private func settingsHint(_ texts: [String]) -> some View {
        Label(texts.joined(separator: ", ") + " – in Health freigeben?", systemImage: "exclamationmark.triangle")
            .font(.headline)
            .foregroundStyle(.orange)
        Text("iOS sagt Apps nicht, ob der Zugriff abgelehnt wurde. Prüfe in Einstellungen › Apps › Orbit › Health, ob alle Daten aktiviert sind, oder ob Health dafür überhaupt Daten hat.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Button("Einstellungen öffnen", systemImage: "gear") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.bordered)
    }
}
