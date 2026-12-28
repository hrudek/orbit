import SwiftUI

struct OrbitList<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitListHeading) private var heading

    var body: some View {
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
            .environment(\.orbitListHeading, nil)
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

    static var margin: CGFloat { 16 }
    static var topMargin: CGFloat { 4 }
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
