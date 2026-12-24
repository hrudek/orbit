import SwiftUI

extension MiniAppWidgetFamily {
    var title: String {
        switch self {
        case .systemSmall: "Small"
        case .systemMedium: "Medium"
        case .systemLarge: "Large"
        case .systemExtraLargePortrait: "Extra large"
        case .accessoryCircular: "Lock Screen circular"
        case .accessoryRectangular: "Lock Screen rectangular"
        case .accessoryInline: "Lock Screen inline"
        }
    }

    var previewSize: CGSize {
        switch self {
        case .systemSmall: CGSize(width: 170, height: 170)
        case .systemMedium: CGSize(width: 364, height: 170)
        case .systemLarge: CGSize(width: 364, height: 382)
        case .systemExtraLargePortrait: CGSize(width: 364, height: 594)
        case .accessoryCircular: CGSize(width: 76, height: 76)
        case .accessoryRectangular: CGSize(width: 172, height: 76)
        case .accessoryInline: CGSize(width: 257, height: 26)
        }
    }
}

extension MiniAppManifest {
    /// Whether components of this widget take their own taps with the data it shows now.
    func hasTaps(_ family: MiniAppWidgetFamily, in context: DataContext) -> Bool {
        family.opensLinks && widgets[family]?.visibleNodes(in: context).contains { $0.node.tap(in: $0.context) != nil } == true
    }
}

/// A Home Screen widget drawn in the app at the given size.
struct WidgetFace: View {
    let app: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext
    let size: CGSize
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BoardLayout.corner, style: .continuous)
        MiniAppWidgetContent(manifest: app, family: family, context: context)
            .padding(family == .systemSmall && size.width < 160 ? 12 : 16)
            .frame(width: size.width, height: size.height)
            .background {
                if let fill = app.widgets.background {
                    MiniAppWidgetBackground(tint: app.tintColor, fill: fill)
                } else {
                    Color.orbitSurface.overlay(app.tintColor.opacity(0.06))
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.orbitHairline, lineWidth: 1 / displayScale) }
            .contentShape(shape)
            // Widgets do not grow with the text size beyond what their fixed frame holds.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Every size an app declares, scaled down to the available width, never up.
private struct WidgetPreview: View {
    let app: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext

    var body: some View {
        let size = family.previewSize
        ScaledToFit(size: outer(size)) {
            if family.isAccessory {
                MiniAppWidgetContent(manifest: app, family: family, context: context)
                    .frame(width: size.width, height: size.height)
                    .padding(10)
                    .background(Color.black, in: .rect(cornerRadius: 18, style: .continuous))
                    .environment(\.colorScheme, .dark)
            } else {
                WidgetFace(app: app, family: family, context: context, size: size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(family.title) widget of \(app.name)")
    }

    private func outer(_ size: CGSize) -> CGSize {
        family.isAccessory ? CGSize(width: size.width + 20, height: size.height + 20) : size
    }
}

private struct ScaledToFit<Content: View>: View {
    let size: CGSize
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .frame(maxWidth: size.width, maxHeight: size.height)
            .overlay {
                GeometryReader { proxy in
                    content
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(proxy.size.width / size.width, anchor: .topLeading)
                }
            }
    }
}

/// The widgets of an app that is not installed yet, without data, links or actions.
struct InertWidgets: View {
    let app: MiniAppManifest

    var body: some View {
        ForEach(app.widgets.families, id: \.self) { family in
            VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
                Text(family.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                WidgetPreview(app: app, family: family, context: DataContext(snapshot: DataSnapshot()))
            }
        }
    }
}

struct WidgetsPage: View {
    let id: String
    let model: OrbitModel

    var body: some View {
        if let app = model.manifest(id: id) {
            List {
                if let notice = model.healthNotice(for: app) {
                    Section {
                        HealthNoticeView(notice: notice, model: model)
                    }
                }
                ForEach(app.widgets.families, id: \.self) { family in
                    Section {
                        TimelineView(.everyMinute) { timeline in
                            WidgetPreview(app: app, family: family,
                                          context: DataContext(snapshot: model.actions.snapshot(model.snapshot, for: app, now: timeline.date),
                                                               date: timeline.date))
                        }
                        .frame(maxWidth: .infinity)
                        .widgetRow()
                        if MiniAppManifest.boardFamilies.contains(family) {
                            BoardSizeButton(app: app, family: family, model: model)
                                .buttonStyle(.bordered)
                                .frame(maxWidth: .infinity)
                                .padding(.top, OrbitSpacing.s)
                                .widgetRow()
                        }
                    } header: {
                        Text(family.title)
                    }
                }
                Section {
                    Steps(WidgetSteps.home(app.name))
                } header: {
                    Text("On the Home Screen")
                }
                if app.widgets.families.contains(where: \.isAccessory) {
                    Section {
                        Steps(WidgetSteps.lock(app.name))
                    } header: {
                        Text("On the Lock Screen")
                    }
                }
                if !app.permissions.isEmpty {
                    Section {
                        NavigationLink("Review Data Access", value: OrbitPage.setup(.permissions))
                    }
                }
            }
            .navigationTitle("Widgets")
            .onAppear { model.updateBoard { $0.seen(id) } }
        } else {
            MissingApp()
        }
    }
}

private extension View {
    func widgetRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

private struct BoardSizeButton: View {
    let app: MiniAppManifest
    let family: MiniAppWidgetFamily
    let model: OrbitModel

    var body: some View {
        let shown = model.board.tiles.first { $0.appID == app.id }?.family
        Button {
            model.updateBoard { $0.setTile(app.id, family: shown == family ? nil : family) }
        } label: {
            if shown == family {
                Label("On Board", systemImage: "checkmark")
            } else {
                Label(shown == nil ? "Add to Board" : "Use This Size on Board", systemImage: "rectangle.3.group")
            }
        }
        .accessibilityHint(shown == family ? "Removes it from the Board" : "")
    }
}

enum WidgetSteps {
    static func home(_ app: String) -> [String] {
        ["Touch and hold an empty spot on the Home Screen, then tap Edit and Add Widget.",
         "Search for Orbit and choose the “App” widget in the size you want.",
         "Touch and hold the widget, tap Edit Widget and choose \(app)."]
    }

    static func lock(_ app: String) -> [String] {
        ["Touch and hold the Lock Screen, then tap Customize and Lock Screen.",
         "Tap the widget area and, under Orbit, choose the “App” widget.",
         "Tap the widget and choose \(app)."]
    }
}
