import SwiftUI

struct PageActions {
    let needsAttention: Bool
    let openSettings: () -> Void
    let newApp: () -> Void
    let addShortcut: () -> Void
    let ask: () -> Void
}

struct OrbitPage<Options: View, Content: View>: View {
    let title: String
    let actions: PageActions
    @ViewBuilder let options: Options
    @ViewBuilder let content: Content
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OrbitSpacing.s) {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(theme.primary)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, OrbitSpacing.xs)
            .padding(.bottom, OrbitSpacing.l)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: actions.needsAttention ? "gear.badge" : "gearshape", action: actions.openSettings)
                    .tint(theme.primary)
                    .accessibilityValue(actions.needsAttention ? "Needs attention" : "")
            }
            .prefersVerticalBar()
            ToolbarItemGroup(placement: .topBarTrailing) {
                options
                Menu("Add", systemImage: "plus") {
                    Button("New App or Widget", systemImage: "sparkles", action: actions.newApp)
                    Button("Add Shortcut", systemImage: "arrow.up.forward.app", action: actions.addShortcut)
                    Button("Ask Orbit", systemImage: "bubble.left.and.text.bubble.right", action: actions.ask)
                }
                .tint(theme.accent)
            }
            .prefersVerticalBar()
        }
    }
}

struct LayoutMenu<Sorting: View>: View {
    @Binding var layout: GalleryLayout
    var choices: [GalleryLayout] = [.grid, .large, .list]
    @ViewBuilder let sorting: Sorting
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Menu("Layout", systemImage: layout.symbol) {
            Picker("Layout", selection: $layout) {
                ForEach(choices, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            sorting
        }
        .tint(theme.primary)
    }
}

extension ToolbarContent {
    /// Puts the items into the bar beside the content where the system has one, as on the iPhone Duo.
    @ToolbarContentBuilder func prefersVerticalBar() -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            axisBehavior(.verticalPreferred)
        } else {
            self
        }
    }
}

/// A message on the wallpaper with what to do about it.
struct GalleryMessage<Actions: View>: View {
    let title: String
    let symbol: String
    let text: String
    @ViewBuilder let actions: Actions
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: OrbitSpacing.xs) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(theme.primary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.primary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(theme.primary.opacity(0.85))
            actions
                .buttonStyle(.glassProminent)
                .padding(.top, OrbitSpacing.xs)
        }
        .multilineTextAlignment(.center)
        .padding(OrbitSpacing.l)
        .frame(maxWidth: .infinity)
        .orbitGlass(radius: theme.tileRadius)
    }
}

struct GallerySection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.primary)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(.top, OrbitSpacing.xs)
    }
}
