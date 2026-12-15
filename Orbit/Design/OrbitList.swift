import SwiftUI

/// A grouped list in the theme: inset cards with rounded corners and a margin to the window edge, a translucent
/// row fill on the window's frosted glass and faint separators. Settings and its pages use it in place of `List` and
/// `Form`. A page heading set with `orbitListHeading` comes first and scrolls with the rows.
struct OrbitList<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitListHeading) private var heading

    var body: some View {
        // The list sits beside a side safe area such as the iPhone Duo's system column rather than under it: a
        // list reaching under it lays its rows out to the screen edge but clips their fill at the safe area.
        GeometryReader { proxy in
            List {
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
                    .listRowBackground(theme.rowFill)
                    .listRowSeparatorTint(theme.primary.opacity(theme.night ? 0.1 : 0.08))
            }
            // A list further down, in a sheet say, starts without the page's heading.
            .environment(\.orbitListHeading, nil)
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, Self.margin, for: .scrollContent)
            .contentMargins(.top, Self.topMargin, for: .scrollContent)
            .tint(theme.accent)
            .padding(.leading, proxy.safeAreaInsets.leading)
            .padding(.trailing, proxy.safeAreaInsets.trailing)
        }
        .ignoresSafeArea(.container, edges: .horizontal)
    }

    /// The gap between the cards and the list's edges.
    static var margin: CGFloat { 16 }
    static var topMargin: CGFloat { 4 }
}

extension EnvironmentValues {
    /// The heading of the page around an `OrbitList`, shown as its first row so it scrolls away with the content.
    @Entry var orbitListHeading: AnyView?
}

/// A settings row: a tinted symbol tile, the title with an optional detail line, and trailing content such as a
/// status. Wrap it in a `NavigationLink` for a page one level down.
struct OrbitSettingsRow<Trailing: View>: View {
    let title: String
    let symbol: String
    var detail: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            OrbitSymbolTile(symbol: symbol)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .foregroundStyle(theme.primary)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                        .lineLimit(2)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            trailing
                .lineLimit(1)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
    }
}

/// The small rounded tile with an accent symbol at the start of a settings row.
struct OrbitSymbolTile: View {
    let symbol: String
    var size: CGFloat = 30
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: size, height: size)
            .background(theme.accent.opacity(theme.night ? 0.2 : 0.13),
                        in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

/// A status as a small capsule: green when set up, grey when not, red on an error.
struct OrbitBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
    }
}
