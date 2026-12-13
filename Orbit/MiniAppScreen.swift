import SwiftUI

struct MiniAppScreen: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let isBuiltin: Bool
    let isModifiedBuiltin: Bool
    let perform: (Action) -> Void

    enum Action {
        case showWidgets, edit, delete, restore
    }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: timeline.date), tint: app.tintColor)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(app.name)
        .toolbar {
            if !app.widgets.families.isEmpty {
                Button("Widgets", systemImage: "square.grid.2x2") { perform(.showWidgets) }
            }
            Menu("Mehr", systemImage: "ellipsis.circle") {
                Button("Mit KI ändern …", systemImage: "sparkles") { perform(.edit) }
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
