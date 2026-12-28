import SwiftUI

/// The keys a phone's keyboard lacks, on glass above it. They stay without the keyboard, to answer a program.
struct TerminalKeyBar: View {
    let surface: TerminalSurface
    private let keyboard = KeyboardState.shared
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: OrbitSpacing.xs) {
            ViewThatFits(in: .horizontal) {
                keys
                ScrollView(.horizontal) { keys }
                    .scrollIndicators(.hidden)
            }
            .clipShape(.capsule)
            .orbitGlass(in: .capsule)
            Spacer(minLength: 0)
            symbol(keyboard.isVisible ? "keyboard.chevron.compact.down" : "keyboard", keyboard.isVisible ? "Hide keyboard" : "Show keyboard") {
                if keyboard.isVisible { KeyboardState.dismiss() } else { surface.focus() }
            }
            .frame(width: OrbitSpacing.minTarget)
            .orbitGlass(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, OrbitSpacing.s)
        .padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: surface.isControlLatched)
    }

    private var keys: some View {
        HStack(spacing: 0) {
            key("esc", label: "Escape") { surface.press(.escape) }
            key("tab", label: "Tab") { surface.press(.tab) }
            control
            divider
            arrow("arrow.left", "Left", .arrowLeft)
            arrow("arrow.down", "Down", .arrowDown)
            arrow("arrow.up", "Up", .arrowUp)
            arrow("arrow.right", "Right", .arrowRight)
            symbol("return", "Return") { surface.press(.enter) }
            divider
            ForEach(["|", "/", "~", "-"], id: \.self) { sign in
                key(sign, label: sign) { surface.type(sign) }
            }
            divider
            symbol("doc.on.clipboard", "Paste") { surface.paste() }
        }
        .padding(.horizontal, OrbitSpacing.xs)
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 18).padding(.horizontal, 2)
    }

    private var control: some View {
        Button { surface.isControlLatched.toggle() } label: {
            Text("ctrl")
                .keyLabel()
                .foregroundStyle(surface.isControlLatched ? .black : .white)
                .background(surface.isControlLatched ? theme.accent : .clear, in: .capsule.inset(by: 7))
        }
        .accessibilityLabel("Control")
        .accessibilityHint("Applies to the next key")
        .accessibilityAddTraits(surface.isControlLatched ? .isSelected : [])
    }

    private func key(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).keyLabel() }
            .accessibilityLabel(label)
    }

    private func arrow(_ image: String, _ label: String, _ key: TerminalKey.Special) -> some View {
        symbol(image, label) { surface.press(key) }
            .buttonRepeatBehavior(.enabled)
    }

    private func symbol(_ image: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: image).keyLabel() }
            .accessibilityLabel(label)
    }
}

private extension View {
    func keyLabel() -> some View {
        font(.system(size: 15, weight: .medium, design: .monospaced))
            .frame(minWidth: 35, minHeight: OrbitSpacing.minTarget)
            .contentShape(.rect)
    }
}
