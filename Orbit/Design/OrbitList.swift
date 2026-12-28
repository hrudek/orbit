import SwiftUI

/// The grouped rows of settings and sheets, on quiet panels.
struct OrbitList<Selection: Hashable, Content: View>: View {
    var selection: Binding<Set<Selection>>?
    @ViewBuilder var content: Content
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitListHeading) private var heading

    var body: some View {
        GeometryReader { proxy in
            List(selection: selection) {
                if let heading {
                    Section {
                        heading
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .listSectionSpacing(0)
                }
                Group { content }
                    .labelStyle(OrbitRowLabelStyle())
                    .listRowBackground(theme.rowFill)
                    .listRowSeparatorTint(theme.primary.opacity(theme.night ? 0.1 : 0.08))
            }
            .environment(\.orbitListHeading, nil)
            .environment(\.defaultMinListRowHeight, 50)
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.leading, Self.margin + proxy.safeAreaInsets.leading, for: .scrollContent)
            .contentMargins(.trailing, Self.margin + proxy.safeAreaInsets.trailing, for: .scrollContent)
            .contentMargins(.top, Self.topMargin, for: .scrollContent)
            .tint(theme.accent)
            // Inside the safe area a list still runs under a bar beside it and cuts the backgrounds of its rows there.
            .ignoresSafeArea(.container, edges: .horizontal)
        }
    }

    private static var margin: CGFloat { OrbitSpacing.m }
    private static var topMargin: CGFloat { OrbitSpacing.xxs }
}

extension OrbitList where Selection == Never {
    init(@ViewBuilder content: () -> Content) {
        self.init(selection: nil, content: content)
    }
}

extension EnvironmentValues {
    @Entry var orbitListHeading: AnyView? = nil
}

struct OrbitSettingsRow<Trailing: View>: View {
    let title: String
    let symbol: String
    var detail: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.orbitTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: OrbitSpacing.xxs))
            : AnyLayout(HStackLayout(spacing: OrbitSpacing.xs))
        HStack(spacing: OrbitSpacing.s) {
            OrbitSymbolTile(symbol: symbol)
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .foregroundStyle(theme.primary)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
                    .layoutPriority(1)
            }
        }
        .contentShape(.rect)
    }
}

extension OrbitSettingsRow where Trailing == EmptyView {
    init(title: String, symbol: String, detail: String? = nil) {
        self.init(title: title, symbol: symbol, detail: detail) { EmptyView() }
    }
}

struct OrbitSymbolTile: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .modifier(SymbolTile())
    }
}

private struct SymbolTile: ViewModifier {
    @Environment(\.orbitTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34

    func body(content: Content) -> some View {
        content
            .font(.system(size: size * 0.48, weight: .medium))
            .foregroundStyle(theme.primary)
            .frame(width: size, height: size)
            .background(theme.primary.opacity(0.09), in: .rect(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Puts the symbol of every label in a list on a tile.
private struct OrbitRowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: OrbitSpacing.s) {
            configuration.icon.modifier(SymbolTile())
            configuration.title
        }
    }
}

struct OrbitBadge: View {
    let text: String
    let tone: OrbitTone

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(tone)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tone.opacity(0.15), in: Capsule())
    }
}
