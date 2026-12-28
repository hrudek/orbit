import SwiftUI

/// The quiet ground of the screens for reading and settings: the wallpaper shows through softly.
struct QuietBackdrop: View {
    var tint: Color?
    @Environment(\.orbitTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        theme.sheetFill
            .opacity(reduceTransparency || contrast == .increased ? 1 : theme.night ? 0.8 : 0.72)
            .overlay(alignment: .top) {
                if let tint { TintWash(tint: tint) }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

private struct TintWash: View {
    let tint: Color
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        LinearGradient(colors: [tint.opacity(theme.night ? 0.42 : 0.3), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 420)
    }
}

/// A sheet with its own navigation bar, a grabber and a round close button. The button stands on the trailing side,
/// or on the leading side of a sheet that ends with an action such as Save.
struct OrbitSheet<Content: View>: View {
    let title: String
    var tint: Color?
    var detents: Set<PresentationDetent> = [.large]
    var closeEdge = HorizontalEdge.trailing
    var close: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: closeEdge == .leading ? .topBarLeading : .topBarTrailing) {
                        Button("Close", systemImage: "xmark") { if let close { close() } else { dismiss() } }
                            .labelStyle(.iconOnly)
                            .tint(theme.primary)
                    }
                }
        }
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationBackground {
            theme.sheetFill.overlay(alignment: .top) {
                TintWash(tint: tint ?? theme.accent.opacity(0.5))
            }
        }
    }
}

/// The answers at the end of a sheet: one that stands out and a quieter one below it.
struct SheetActions<Primary: View, Secondary: View>: View {
    @ViewBuilder let primary: Primary
    @ViewBuilder let secondary: Secondary

    var body: some View {
        VStack(spacing: OrbitSpacing.xs) {
            primary
                .orbitProminent()
                .controlSize(.large)
            secondary
                .orbitHitTarget()
        }
        .padding(.horizontal, OrbitSpacing.l)
        .padding(.vertical, OrbitSpacing.xs)
    }
}

extension View {
    /// The one button that stands out; without glass on a row of a panel.
    func orbitProminent(glass: Bool = true) -> some View {
        modifier(ProminentButton(glass: glass))
    }

    /// A quiet panel for text and rows.
    func orbitPanel(radius: CGFloat) -> some View {
        modifier(OrbitPanel(radius: radius))
    }
}

private struct ProminentButton: ViewModifier {
    let glass: Bool
    @Environment(\.orbitTheme) private var theme

    func body(content: Content) -> some View {
        if glass {
            content.buttonStyle(.glassProminent).foregroundStyle(theme.onAccent)
        } else {
            content.buttonStyle(.borderedProminent).foregroundStyle(theme.onAccent)
        }
    }
}

private struct OrbitPanel: ViewModifier {
    let radius: CGFloat
    @Environment(\.orbitTheme) private var theme

    func body(content: Content) -> some View {
        content.background(theme.rowFill, in: .rect(cornerRadius: radius, style: .continuous))
    }
}

/// The colour of a state, readable on a panel in light and dark.
enum OrbitTone: ShapeStyle {
    case accent, ok, warning, critical, plain

    func resolve(in environment: EnvironmentValues) -> Color {
        let theme = environment.orbitTheme
        return switch self {
        case .accent: theme.accent
        case .ok: theme.ok
        case .warning: theme.warning
        case .critical: theme.critical
        case .plain: theme.secondary
        }
    }
}

struct SetupStatus {
    let text: String
    let tone: OrbitTone

    init(_ text: String, _ tone: OrbitTone) {
        self.text = text
        self.tone = tone
    }
}

struct StatusDot: View {
    let status: SetupStatus
    @Environment(\.orbitTheme) private var theme

    init(_ status: SetupStatus) {
        self.status = status
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: status.tone == .plain ? "circle" : "circle.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(status.tone)
                .accessibilityHidden(true)
            Text(status.text)
                .foregroundStyle(status.tone == .plain ? theme.secondary : theme.primary)
        }
        .font(.subheadline)
    }
}

/// A message in a list or on a sheet; only its symbol carries the colour.
struct OrbitNote: View {
    let text: String
    var symbol = "exclamationmark.triangle.fill"
    var tone = OrbitTone.warning
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OrbitSpacing.xs) {
            Image(systemName: symbol)
                .foregroundStyle(tone)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(theme.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
